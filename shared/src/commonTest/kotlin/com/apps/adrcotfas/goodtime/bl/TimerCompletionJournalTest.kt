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
import com.apps.adrcotfas.goodtime.data.model.toLocal
import com.apps.adrcotfas.goodtime.data.settings.PersistedTimerState
import com.apps.adrcotfas.goodtime.fakes.FakeSessionDao
import com.apps.adrcotfas.goodtime.fakes.FakeSettingsRepository
import com.apps.adrcotfas.goodtime.fakes.FakeTimeProvider
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class TimerCompletionJournalTest {
    private val settings = FakeSettingsRepository()
    private val rows = mutableMapOf<Long, Session>()
    private val finished = PersistedTimerState(
        state = TimerState.FINISHED.ordinal,
        type = TimerType.FOCUS.ordinal,
    )
    private val session = Session.create(1_500_000, 25, 0, "project", true)

    private fun journal(insert: suspend (Session) -> Unit = { rows[it.id] = it }) =
        TimerCompletionJournal(settings, { minOf(0L, rows.keys.minOrNull() ?: 0L) - 1 }, insert)

    @Test
    fun `crash before Room insert leaves the completed state and pending session recoverable`() = runTest {
        assertFailsWith<IllegalStateException> {
            journal { error("simulated process loss before insert") }.checkpoint(finished, session)
        }
        assertEquals(finished, settings.settings.value.persistedTimerState)
        val pending = assertNotNull(settings.settings.value.pendingTimerSession)
        assertEquals(-1L, pending.id)
        assertEquals(0, rows.size)

        journal().recover()

        assertEquals(session.copy(id = pending.id), rows[pending.id])
        assertNull(settings.settings.value.pendingTimerSession)
        assertEquals(finished, settings.settings.value.persistedTimerState)
    }

    @Test
    fun `crash after Room insert replays the same ID without duplication`() = runTest {
        assertFailsWith<IllegalStateException> {
            journal {
                rows[it.id] = it
                error("simulated loss after insert, before journal clear")
            }.checkpoint(finished, session)
        }
        assertEquals(1, rows.size)
        assertNotNull(settings.settings.value.pendingTimerSession)

        journal().recover()
        journal().recover()

        assertEquals(1, rows.size)
        assertNull(settings.settings.value.pendingTimerSession)

        // A second genuine completion, even with identical attributes, is a
        // distinct session and must not be deduplicated by timestamp/duration.
        journal().checkpoint(finished, session)
        assertEquals(setOf(-1L, -2L), rows.keys)
    }

    @Test
    fun `subsequent timer checkpoint drains a pending completion first`() = runTest {
        assertFailsWith<IllegalStateException> {
            journal { error("interrupted insert") }.checkpoint(finished, session)
        }
        val running = finished.copy(state = TimerState.RUNNING.ordinal)
        journal().checkpoint(running, null)

        assertEquals(1, rows.size)
        assertEquals(running, settings.settings.value.persistedTimerState)
        assertNull(settings.settings.value.pendingTimerSession)
    }

    @Test
    fun `finish and next start stay ordered even in the same turn`() = runTest {
        val time = FakeTimeProvider().apply {
            elapsedRealtime = 1_500_000
            bootIdentity = "boot"
        }
        val persistence = DurableTimerPersistence(journal(), time, backgroundScope)
        persistence.onEvent(Event.Start(runtimeState = TimerRuntimeState(state = TimerState.RUNNING)))
        persistence.stageSession(session)
        persistence.onEvent(
            Event.Finished(
                type = TimerType.FOCUS,
                autostartNextSession = true,
                runtimeState = TimerRuntimeState(state = TimerState.FINISHED),
            ),
        )
        persistence.onEvent(Event.Start(runtimeState = TimerRuntimeState(state = TimerState.RUNNING, type = TimerType.BREAK)))
        persistence.flush()

        val state = assertNotNull(settings.settings.value.persistedTimerState)
        assertEquals(TimerState.RUNNING.ordinal, state.state)
        assertEquals(TimerType.BREAK.ordinal, state.type)
        assertEquals("boot", state.bootId)
        assertEquals(1, rows.size)
        assertNull(settings.settings.value.pendingTimerSession)
    }

    @Test
    fun `journal replay replaces its negative ID and generated IDs remain positive`() = runTest {
        val dao = FakeSessionDao()
        val journalId = dao.nextJournalId()
        assertEquals(-1L, journalId)

        val row = session.copy(id = journalId).toLocal()
        dao.insert(row)
        dao.insert(row.copy(notes = "replayed"))

        assertEquals(listOf(row.copy(notes = "replayed")), dao.selectAll().first())
        assertEquals(-2L, dao.nextJournalId())
        assertEquals(1L, dao.insert(session.toLocal()))
        dao.delete(listOf(1L))
        assertEquals(2L, dao.insert(session.toLocal()))
        assertEquals(-2L, dao.nextJournalId())
    }
}
