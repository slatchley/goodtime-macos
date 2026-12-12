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
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Instant

class FocusHistoryTest {
    @Test
    fun weekUsesLocalCalendarDaysAndFiltersNonFocusSessions() {
        val zone = TimeZone.of("America/New_York")
        fun session(time: String) = Session.default().copy(timestamp = Instant.parse(time).toEpochMilliseconds(), duration = 10)
        val today = session("2026-03-09T04:00:00Z")
        val sessions =
            listOf(
                session("2026-03-03T04:59:59Z"),
                session("2026-03-03T05:00:00Z"),
                session("2026-03-09T03:59:59Z"),
                today,
                today,
                today.copy(isWork = false),
                today.copy(isArchived = true),
            )
        assertEquals(
            listOf(10L, 0L, 0L, 0L, 0L, 10L, 20L),
            focusWeek(sessions, LocalDate(2026, 3, 9), zone),
        )
        assertEquals(
            listOf(10L, 0L, 0L, 0L, 0L, 10L, 30L),
            focusWeek(sessions, LocalDate(2026, 3, 9), zone, includeArchived = true),
        )
    }

    @Test
    fun dateLabelReflectsLocalDate() {
        assertTrue(localDateLabel(0).isNotBlank())
        assertTrue(localDateLabel(0) != localDateLabel(172_800_000))
    }
}
