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
import kotlinx.datetime.DatePeriod
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlinx.datetime.minus
import kotlinx.datetime.toLocalDateTime
import kotlin.time.Instant

internal expect fun localDateLabel(millis: Long): String

internal fun focusWeek(
    sessions: List<Session>,
    today: LocalDate,
    zone: TimeZone,
    includeArchived: Boolean = false,
): List<Long> {
    val totals =
        sessions
            .filter { it.isWork && (includeArchived || !it.isArchived) }
            .groupBy { Instant.fromEpochMilliseconds(it.timestamp).toLocalDateTime(zone).date }
            .mapValues { (_, entries) -> entries.sumOf { it.duration } }
    return (6 downTo 0).map { totals[today.minus(DatePeriod(days = it))] ?: 0L }
}
