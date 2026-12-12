/**
 *     Goodtime Productivity
 *     Copyright (C) Adrian Cotfas
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     This program is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */
package com.apps.adrcotfas.goodtime

import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.room.Room
import co.touchlab.kermit.Logger
import co.touchlab.kermit.StaticConfig
import com.apps.adrcotfas.goodtime.bl.BreakBudgetManager
import com.apps.adrcotfas.goodtime.bl.FinishActionType
import com.apps.adrcotfas.goodtime.bl.FinishedSessionsHandler
import com.apps.adrcotfas.goodtime.bl.StreakManager
import com.apps.adrcotfas.goodtime.bl.TimerManager
import com.apps.adrcotfas.goodtime.bl.TimerState
import com.apps.adrcotfas.goodtime.bl.TimerStatePersistenceListener
import com.apps.adrcotfas.goodtime.bl.TimerStateRestoration
import com.apps.adrcotfas.goodtime.bl.createTimeProvider
import com.apps.adrcotfas.goodtime.bl.focusWeek
import com.apps.adrcotfas.goodtime.bl.getBaseTime
import com.apps.adrcotfas.goodtime.bl.isFocus
import com.apps.adrcotfas.goodtime.bl.localDateLabel
import com.apps.adrcotfas.goodtime.data.local.DATABASE_NAME
import com.apps.adrcotfas.goodtime.data.local.DatabaseHolder
import com.apps.adrcotfas.goodtime.data.local.LocalDataRepositoryImpl
import com.apps.adrcotfas.goodtime.data.local.ProductivityDatabase
import com.apps.adrcotfas.goodtime.data.model.TimerProfile
import com.apps.adrcotfas.goodtime.data.settings.SettingsRepositoryImpl
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.datetime.TimeZone
import kotlinx.datetime.toLocalDateTime
import okio.Path.Companion.toPath
import kotlin.time.Instant

class MacSnapshot internal constructor(
    val running: Boolean,
    val paused: Boolean,
    val finished: Boolean,
    val focus: Boolean,
    val seconds: Long,
    val workMinutes: Int,
    val breakMinutes: Int,
    val dateLabel: String,
    val week: List<Long>,
)

/** One instance per app. All commands and callbacks run on the main queue. */
class MacTimer(
    directory: String,
    private val onChange: (MacSnapshot) -> Unit,
    onError: (String) -> Unit,
) {
    private val scope =
        CoroutineScope(
            SupervisorJob() + Dispatchers.Main +
                CoroutineExceptionHandler { _, error -> onError(error.message ?: "Failed to load timer") },
        )
    private val clock = createTimeProvider()
    private val log = Logger(StaticConfig())
    private val database =
        DatabaseHolder(Room.databaseBuilder<ProductivityDatabase>(name = "$directory/$DATABASE_NAME")).current
    private val settings =
        SettingsRepositoryImpl(
            PreferenceDataStoreFactory.createWithPath(
                produceFile = { "$directory/productivity_settings.preferences_pb".toPath() },
            ),
            log,
        )
    private val repository =
        LocalDataRepositoryImpl(database.sessionsDao(), database.labelsDao(), database.timerProfileDao(), settings, scope)
    private val timer =
        TimerManager(
            repository,
            settings,
            listOf(TimerStatePersistenceListener(settings, clock, scope, log)),
            clock,
            FinishedSessionsHandler(scope, repository, settings, log),
            BreakBudgetManager(settings, clock, scope, log),
            StreakManager(settings, clock, scope, log),
            log,
            scope,
            TimerStateRestoration(settings, clock, log),
        )

    private val history =
        flow {
            while (true) {
                val zone = TimeZone.currentSystemDefault()
                emit(Instant.fromEpochMilliseconds(clock.now()).toLocalDateTime(zone).date to zone)
                delay(30_000)
            }
        }.distinctUntilChanged().flatMapLatest { (today, zone) ->
            val now = clock.now()
            val date = localDateLabel(now)
            // Include a full extra day for time-zone and daylight saving transitions.
            repository.selectSessionsAfter(now - 8L * 86_400_000).map { sessions ->
                date to focusWeek(sessions, today, zone)
            }
        }

    init {
        scope.launch {
            timer.awaitReady()
            timer.catchUpIfExpired()
            timer.timerData.combine(history) { data, stats -> data to stats }.collectLatest { (data, stats) ->
                val state = data.runtime.state
                do {
                    if (timer.catchUpIfExpired()) break
                    val remaining = data.getBaseTime(clock).coerceAtLeast(0)
                    onChange(
                        MacSnapshot(
                            state == TimerState.RUNNING,
                            state == TimerState.PAUSED,
                            state == TimerState.FINISHED,
                            data.runtime.type.isFocus,
                            if (state == TimerState.FINISHED) 0 else (remaining + 999) / 1000,
                            data.label.profile.workDuration,
                            data.label.profile.breakDuration,
                            stats.first,
                            stats.second,
                        ),
                    )
                    if (state != TimerState.RUNNING) break
                    delay(1000)
                } while (isActive)
            }
        }
    }

    fun primaryAction() {
        if (timer.catchUpIfExpired()) return
        when (timer.timerData.value.runtime.state) {
            TimerState.RESET -> timer.start()
            TimerState.RUNNING, TimerState.PAUSED -> timer.toggle()
            TimerState.FINISHED -> timer.next()
        }
    }

    fun reset() = timer.reset(FinishActionType.MANUAL_DO_NOTHING)

    fun setDurations(
        focus: Int,
        rest: Int,
    ) {
        if (focus !in 1..120 || rest !in 1..60 || timer.timerData.value.runtime.state != TimerState.RESET) return
        scope.launch {
            repository.insertTimerProfileAndSetDefault(
                TimerProfile(name = "$focus/$rest", workDuration = focus, breakDuration = rest),
            )
        }
    }

    fun close() {
        scope.cancel()
        database.close()
    }
}
