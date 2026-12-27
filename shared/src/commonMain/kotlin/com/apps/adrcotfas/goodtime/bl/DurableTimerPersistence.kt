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
package com.apps.adrcotfas.goodtime.bl

import com.apps.adrcotfas.goodtime.data.model.Session
import com.apps.adrcotfas.goodtime.data.settings.PersistedTimerState
import com.apps.adrcotfas.goodtime.data.settings.SettingsRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Write-ahead journal for the desktop timer. The next timer state and the
 * session to insert are written in a single DataStore transaction before
 * touching Room. Replaying a pending session uses the same explicit row ID.
 * No other desktop history edits may run until [flush] has completed.
 */
internal class TimerCompletionJournal(
    private val settings: SettingsRepository,
    private val nextId: suspend () -> Long,
    private val insert: suspend (Session) -> Unit,
) {
    suspend fun recover() {
        val entry = settings.settings.first().pendingTimerSession ?: return
        insert(entry)
        settings.update { it.copy(pendingTimerSession = null) }
    }

    suspend fun checkpoint(
        state: PersistedTimerState?,
        session: Session?,
    ) {
        recover()
        val pending = session?.copy(id = nextId())
        settings.update { it.copy(persistedTimerState = state, pendingTimerSession = pending) }
        recover()
    }
}

/** Called on the main queue, just like TimerManager. */
internal class DurableTimerPersistence(
    private val journal: TimerCompletionJournal,
    private val clock: TimeProvider,
    private val scope: CoroutineScope,
) : EventListener {
    private data class Write(val state: PersistedTimerState?, val session: Session?)

    private val writes = ArrayDeque<Write>()
    private val lock = Mutex()
    private var stagedSession: Session? = null
    private var failure: Exception? = null

    // TimerManager emits the corresponding Finished/Start/Reset event
    // synchronously after handing over a session.
    fun stageSession(session: Session) {
        check(stagedSession == null)
        stagedSession = session
    }

    override fun onEvent(event: Event) {
        val runtime = when (event) {
            is Event.Start -> event.runtimeState
            is Event.Pause -> event.runtimeState
            is Event.Finished -> event.runtimeState
            Event.Reset -> null
            else -> return
        }
        val state = runtime?.let {
            val now = clock.now()
            PersistedTimerState.from(
                runtime = it,
                savedAtWallClock = now,
                endTimeWallClock = now - clock.elapsedRealtime() + it.endTime,
                bootId = clock.bootId(),
            )
        }
        writes.addLast(Write(state, stagedSession))
        stagedSession = null
        scope.launch { flush() }
    }

    suspend fun flush() = lock.withLock {
        failure?.let { throw it }
        try {
            journal.recover()
            while (writes.isNotEmpty()) {
                val write = writes.first()
                journal.checkpoint(write.state, write.session)
                writes.removeFirst()
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            // Stop issuing new checkpoints until the app is reopened and the
            // last durable checkpoint can be replayed safely.
            failure = error
            throw error
        }
    }
}
