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

import androidx.room.immediateTransaction
import androidx.room.useWriterConnection
import com.apps.adrcotfas.goodtime.data.local.LocalDataRepository
import com.apps.adrcotfas.goodtime.data.local.ProductivityDatabase
import com.apps.adrcotfas.goodtime.data.model.Label
import com.apps.adrcotfas.goodtime.data.model.Session
import com.apps.adrcotfas.goodtime.data.model.TimerProfile
import com.apps.adrcotfas.goodtime.data.model.toLocal
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

// An empty project denotes the built-in label, never a user-visible database key.
internal fun String.projectName() = if (this == Label.DEFAULT_LABEL_NAME) "" else this

internal fun String.labelName() = ifEmpty { Label.DEFAULT_LABEL_NAME }

internal fun validProject(name: String) = name.length <= Label.LABEL_NAME_MAX_LENGTH && name == name.trim() &&
    name.none { it.isISOControl() } && name != Label.DEFAULT_LABEL_NAME && name != Label.OTHERS_LABEL_NAME && name != "No project"

@Serializable
data class MacProfile(
    val focus: Int,
    val rest: Int,
    val longRest: Int,
    val interval: Int,
) {
    val title: String
        get() = if (interval == 0) "$focus/$rest" else "$focus/$rest · $longRest every $interval"

    internal fun valid() = focus in 1..120 && rest in 1..60 &&
        ((interval == 0 && longRest == 0) || (interval in 2..12 && longRest in 1..120))

    internal fun toTimerProfile() = TimerProfile(
        name = title,
        workDuration = focus,
        breakDuration = rest,
        isLongBreakEnabled = interval > 0,
        longBreakDuration = if (interval > 0) longRest else TimerProfile.DEFAULT_LONG_BREAK_DURATION,
        sessionsBeforeLongBreak = if (interval > 0) interval else TimerProfile.DEFAULT_SESSIONS_BEFORE_LONG_BREAK,
    )
}

internal fun TimerProfile.macProfile() = MacProfile(
    workDuration,
    breakDuration,
    if (isLongBreakEnabled) longBreakDuration else 0,
    if (isLongBreakEnabled) sessionsBeforeLongBreak else 0,
)

@Serializable
data class MacEntry(
    val timestamp: Long,
    val minutes: Long,
    val interruptions: Long,
    val project: String,
    val notes: String,
    val focus: Boolean,
)

@Serializable
data class MacLibrary(
    val version: Int,
    val projects: List<String>,
    val profiles: List<MacProfile>,
    val sessions: List<MacEntry>,
) {
    internal suspend fun encode() = withContext(Dispatchers.Default) { Json.encodeToString(this@MacLibrary) }
}

internal suspend fun libraryFlow(repo: LocalDataRepository) = combine(
    repo.selectLabelsByArchived(false),
    repo.selectAllTimerProfiles(),
    repo.selectSessionsByIsArchived(false),
) { labels, profiles, sessions ->
    MacLibrary(
        1,
        labels.map { it.name.projectName() }.filter { it.isNotEmpty() }.sorted(),
        profiles.filter { it.isCountdown && it.isBreakEnabled }.map { it.macProfile() }.distinct().sortedBy { it.focus },
        sessions.map { MacEntry(it.timestamp, it.duration, it.interruptions, it.label.projectName(), it.notes, it.isWork) },
    )
}.flowOn(Dispatchers.Default)

internal suspend fun ProductivityDatabase.mergeLibrary(
    json: String,
    existing: MacLibrary,
) = withContext(Dispatchers.Default) {
    val archive = Json.decodeFromString<MacLibrary>(json)
    require(archive.version == 1 && archive.profiles.all { it.valid() })
    val projects = archive.projects.toSet()
    require(projects.all { it.isNotEmpty() && validProject(it) })
    val seen = existing.sessions.toMutableSet()
    val additions = archive.sessions.filter {
        require(it.timestamp in 0..253402300799999L && it.interruptions >= 0)
        // FinishedSessionFactory includes paused time in breaks, which can span multiple days.
        require(it.minutes >= 0 && (!it.focus || it.minutes <= 1440))
        require(it.project.isEmpty() || it.project in projects)
        seen.add(it)
    }
    useWriterConnection { connection ->
        connection.immediateTransaction {
            for (name in projects - existing.projects.toSet()) labelsDao().insert(Label(name = name).toLocal())
            for (profile in archive.profiles.toSet() - existing.profiles.toSet()) {
                timerProfileDao().insert(profile.toTimerProfile().toLocal())
            }
            for (entry in additions) {
                sessionsDao().insert(
                    Session.create(
                        entry.timestamp,
                        entry.minutes,
                        entry.interruptions,
                        entry.project.labelName(),
                        entry.focus,
                        entry.notes,
                    ).toLocal(),
                )
            }
        }
    }
    "Imported ${additions.size} sessions. Existing records kept."
}
