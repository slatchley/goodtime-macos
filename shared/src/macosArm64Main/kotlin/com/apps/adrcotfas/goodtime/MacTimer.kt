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
import androidx.room.immediateTransaction
import androidx.room.useWriterConnection
import co.touchlab.kermit.Logger
import co.touchlab.kermit.StaticConfig
import com.apps.adrcotfas.goodtime.bl.BreakBudgetManager
import com.apps.adrcotfas.goodtime.bl.DurableTimerPersistence
import com.apps.adrcotfas.goodtime.bl.FinishActionType
import com.apps.adrcotfas.goodtime.bl.FinishedSessionsHandler
import com.apps.adrcotfas.goodtime.bl.StreakManager
import com.apps.adrcotfas.goodtime.bl.TimerCompletionJournal
import com.apps.adrcotfas.goodtime.bl.TimerManager
import com.apps.adrcotfas.goodtime.bl.TimerState
import com.apps.adrcotfas.goodtime.bl.TimerStateRestoration
import com.apps.adrcotfas.goodtime.bl.TimerType
import com.apps.adrcotfas.goodtime.bl.createTimeProvider
import com.apps.adrcotfas.goodtime.bl.focusWeek
import com.apps.adrcotfas.goodtime.bl.getBaseTime
import com.apps.adrcotfas.goodtime.bl.isFocus
import com.apps.adrcotfas.goodtime.bl.localDateLabel
import com.apps.adrcotfas.goodtime.data.local.DATABASE_NAME
import com.apps.adrcotfas.goodtime.data.local.DatabaseHolder
import com.apps.adrcotfas.goodtime.data.local.LocalDataRepositoryImpl
import com.apps.adrcotfas.goodtime.data.local.ProductivityDatabase
import com.apps.adrcotfas.goodtime.data.model.Label
import com.apps.adrcotfas.goodtime.data.settings.SettingsRepositoryImpl
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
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
    val project: String,
    val profile: MacProfile,
    val longBreak: Boolean,
    val focusSound: String,
    val breakSound: String,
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
    private val clock = MacBootTimeProvider(createTimeProvider())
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
    private val persistence =
        DurableTimerPersistence(
            TimerCompletionJournal(settings, database.sessionsDao()::nextJournalId) { repository.insertSession(it) },
            clock,
            scope,
        )
    private val timer =
        TimerManager(
            repository,
            settings,
            listOf(persistence),
            clock,
            FinishedSessionsHandler(scope, repository, settings, log, persistence::stageSession),
            BreakBudgetManager(settings, clock, scope, log),
            StreakManager(settings, clock, scope, log),
            log,
            scope,
            TimerStateRestoration(settings, clock, log),
        )

    private val commandLock = Mutex()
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
                // Archiving hides a project from selection, not from Mac statistics.
                date to focusWeek(sessions, today, zone, includeArchived = true)
            }
        }

    init {
        scope.launch {
            timer.awaitReady()
            persistence.flush()
            timer.catchUpIfExpired()
            val sounds = settings.settings.map { it.workFinishedSound to it.breakFinishedSound }.distinctUntilChanged()
            combine(timer.timerData, history, sounds) { data, stats, alarms ->
                Triple(data, stats, alarms)
            }.collectLatest { (data, stats, alarms) ->
                val state = data.runtime.state
                val profile = data.label.profile.macProfile()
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
                            data.getLabelName().projectName(),
                            profile,
                            data.runtime.type == TimerType.LONG_BREAK,
                            alarms.first,
                            alarms.second,
                        ),
                    )
                    if (state != TimerState.RUNNING) break
                    delay(1000)
                } while (isActive)
            }
        }
    }

    fun setSound(
        focus: Boolean,
        name: String,
    ) {
        scope.launch {
            settings.update {
                if (focus) it.copy(workFinishedSound = name) else it.copy(breakFinishedSound = name)
            }
        }
    }

    // Enter the FIFO lock on the calling main queue. A write isn't complete for
    // Start until TimerManager has observed it through Room and DataStore.
    private fun command(action: suspend () -> Unit) {
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            commandLock.withLock {
                timer.awaitReady()
                persistence.flush()
                action()
                persistence.flush()
            }
        }
    }

    fun remainingMillis(): Long {
        val data = timer.timerData.value
        return if (data.runtime.state == TimerState.RUNNING) data.getBaseTime(clock).coerceAtLeast(0) else 0
    }

    fun primaryAction() = command {
        if (timer.catchUpIfExpired()) return@command
        when (timer.timerData.value.runtime.state) {
            TimerState.RESET -> timer.start()
            TimerState.RUNNING, TimerState.PAUSED -> timer.toggle()
            TimerState.FINISHED -> timer.next()
        }
    }

    fun reset() = command { timer.reset(FinishActionType.MANUAL_DO_NOTHING) }

    fun observeLibrary(onChange: (MacLibrary) -> Unit) {
        scope.launch { libraryFlow(repository).collect(onChange) }
    }

    private suspend fun activate(name: String) {
        val label = name.labelName()
        settings.update { it.copy(labelName = label) }
        timer.timerData.first { it.getLabelName() == label }
    }

    fun selectProject(name: String) = command {
        if (timer.timerData.value.runtime.state != TimerState.RESET) return@command
        if (repository.selectLabelByName(name.labelName()).first()?.isArchived == false) activate(name)
    }

    private fun projectCommand(
        callback: (String?) -> Unit,
        action: suspend (List<Label>) -> Unit,
    ) = command {
        val error = try {
            action(repository.selectAllLabels().first().orderedProjects())
            null
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            error.message ?: "Could not update projects."
        }
        callback(error)
    }

    private fun requireIdleIfSelected(name: String): Boolean {
        val data = timer.timerData.value
        val selected = data.getLabelName() == name
        require(!selected || data.runtime.state == TimerState.RESET) { "Reset the timer before changing its project." }
        return selected
    }

    fun saveProject(
        original: String?,
        project: MacProject,
        select: Boolean,
        callback: (String?) -> Unit,
    ) = projectCommand(callback) { labels ->
        val name = project.name.canonicalName()
        require(project.valid() && project.copy(name = name).valid()) { "Enter a valid project name of up to 32 characters." }
        require(labels.none { it.name != original && it.name.canonicalName() == name }) { "This project already exists." }
        val old = original?.let { key -> requireNotNull(labels.find { it.name == key }) { "Project no longer exists." } }
        val selected = original != null && requireIdleIfSelected(original)
        require(!select || (!project.archived && timer.timerData.value.runtime.state == TimerState.RESET)) { "Reset the timer first." }
        // Switch away before a rename so the engine never observes a missing selected label.
        if (selected && (original != name || project.archived)) activate("")
        database.useWriterConnection { connection ->
            connection.immediateTransaction {
                if (old == null) {
                    val order = labels.size.projectOrder(project.favorite)
                    repository.insertLabel(Label(name, project.colorIndex, order, isArchived = project.archived))
                } else {
                    repository.updateLabel(old.name, old.copy(name = name, colorIndex = project.colorIndex))
                    if (old.isArchived != project.archived) repository.updateLabelIsArchived(name, project.archived)
                }
                val positions = labels.mapIndexedNotNull { i, label ->
                    val key = if (label == old) name else label.name
                    val order = i.projectOrder(if (label == old) project.favorite else label.orderIndex < 0)
                    if (order == label.orderIndex) null else key to order
                }
                repository.bulkUpdateLabelOrderIndex(positions)
            }
        }
        if (select || (selected && !project.archived)) activate(name)
    }

    fun reorderProjects(
        names: List<String>,
        callback: (String?) -> Unit,
    ) = projectCommand(callback) { labels ->
        val byName = labels.associateBy { it.name }
        require(names.size == labels.size && names.toSet() == byName.keys) { "Projects changed. Try again." }
        repository.bulkUpdateLabelOrderIndex(names.mapIndexed { i, name -> name to i.projectOrder(byName.getValue(name).orderIndex < 0) })
    }

    // Empty destination keeps sessions under No project. Only null deletes sessions.
    fun removeProject(
        name: String,
        destination: String?,
        callback: (String?) -> Unit,
    ) = projectCommand(callback) { labels ->
        require(labels.any { it.name == name }) { "Project no longer exists." }
        require(destination.isNullOrEmpty() || labels.any { it.name == destination && !it.isArchived && it.name != name }) {
            "Choose another active project."
        }
        if (requireIdleIfSelected(name)) activate("")
        database.useWriterConnection { connection ->
            connection.immediateTransaction {
                if (destination == null) {
                    database.sessionsDao().deleteExcept(emptyList(), listOf(name), true)
                } else {
                    database.sessionsDao().updateLabelByIdsExcept(destination.labelName(), emptyList(), listOf(name), true)
                }
                repository.deleteLabel(name)
            }
        }
    }

    fun setProfile(
        focus: Int,
        rest: Int,
        longRest: Int,
        interval: Int,
    ) = command {
        val profile = MacProfile(focus, rest, longRest, interval)
        if (!profile.valid() || timer.timerData.value.runtime.state != TimerState.RESET) return@command
        repository.insertTimerProfileAndSetDefault(profile.toTimerProfile())
        timer.timerData.first { it.label.profile.macProfile() == profile }
    }

    fun exportLibrary(callback: (json: String?, error: String?) -> Unit) {
        scope.launch {
            val json = try {
                commandLock.withLock {
                    timer.awaitReady()
                    persistence.flush()
                    libraryFlow(repository).first()
                }.encode()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                callback(null, "Could not export archive: ${error.message ?: "Failed to read library"}")
                return@launch
            }
            callback(json, null)
        }
    }

    fun importLibrary(
        json: String,
        callback: (String) -> Unit,
    ) {
        scope.launch {
            val result = try {
                commandLock.withLock {
                    timer.awaitReady()
                    persistence.flush()
                    if (timer.timerData.value.runtime.state != TimerState.RESET) {
                        return@withLock "Reset the timer before importing."
                    }
                    database.mergeLibrary(json, libraryFlow(repository).first())
                }
            } catch (error: IllegalArgumentException) {
                "Invalid Goodtime archive. No data imported."
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                "Could not merge archive: ${error.message}"
            }
            callback(result)
        }
    }

    fun close() {
        scope.cancel()
        database.close()
    }
}
