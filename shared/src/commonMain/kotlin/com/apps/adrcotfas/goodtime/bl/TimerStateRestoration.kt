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

import co.touchlab.kermit.Logger
import com.apps.adrcotfas.goodtime.data.settings.SettingsRepository
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

/**
 * Handles restoration of timer state after app termination.
 * Handles device reboot and restores state.
 * An expired timer is restored as-is: whoever comes next (the alarm via
 * [TimerManager.finish] or the foreground monitor's force finish) finishes it
 * and saves the session; discarding it here would lose the session.
 */
class TimerStateRestoration(
    private val settingsRepo: SettingsRepository,
    private val timeProvider: TimeProvider,
    private val log: Logger,
) {
    suspend fun restoreTimerState(updateTimerData: (TimerRuntimeState) -> Unit) {
        val persistedState =
            settingsRepo.settings
                .map { it.persistedTimerState }
                .first() ?: return

        val now = timeProvider.now()
        val elapsedRealtime = timeProvider.elapsedRealtime()

        log.i { "Attempting to restore timer state: $persistedState" }

        // A new boot can already have a longer uptime than the old session's
        // start time. Prefer the boot identity (unaffected by wall-clock changes).
        val bootId = timeProvider.bootId()
        val deviceRebooted = if (bootId != null && persistedState.bootId != null) {
            bootId != persistedState.bootId
        } else {
            val previousBootWallClock = persistedState.endTimeWallClock - persistedState.endTime
            // Best-effort fallback for legacy Mac checkpoints without a boot ID.
            elapsedRealtime < persistedState.startTime ||
                (
                    bootId != null && previousBootWallClock > 0 &&
                        kotlin.math.abs(now - elapsedRealtime - previousBootWallClock) > 60_000
                    )
        }

        if (deviceRebooted) {
            log.i { "Device was rebooted, recalculating times" }
            // Recalculate times based on wall-clock
            val remainingTime = persistedState.endTimeWallClock - now
            val newEndTime = elapsedRealtime + remainingTime
            // Translate the entire old time axis to the new boot. Keep the
            // pause timestamp as well, so resume deducts time spent paused
            // across the reboot rather than crediting it as focus time.
            val shift = newEndTime - persistedState.endTime
            val runtime = persistedState.toRuntimeState()
            updateTimerData(
                runtime.copy(
                    startTime = runtime.startTime + shift,
                    lastStartTime = runtime.lastStartTime + shift,
                    endTime = newEndTime,
                    lastPauseTime = if (runtime.lastPauseTime == 0L) {
                        0
                    } else {
                        (runtime.lastPauseTime + shift).let { if (it == 0L) -1L else it }
                    },
                ),
            )
            log.i { "Timer state restored after reboot" }
        } else {
            log.i { "Device not rebooted, restoring times directly" }
            // Normal case - elapsedRealtime values still valid
            updateTimerData(persistedState.toRuntimeState())
            log.i { "Timer state restored" }
        }
    }
}
