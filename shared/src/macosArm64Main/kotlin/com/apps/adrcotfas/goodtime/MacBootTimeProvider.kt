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

import com.apps.adrcotfas.goodtime.bl.TimeProvider
import kotlinx.cinterop.ByteVar
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.ULongVar
import kotlinx.cinterop.alloc
import kotlinx.cinterop.allocArray
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.cinterop.toKString
import kotlinx.cinterop.value
import platform.posix.sysctlbyname

internal class MacBootTimeProvider(private val delegate: TimeProvider) : TimeProvider by delegate {
    @OptIn(ExperimentalForeignApi::class)
    private val identity: String? = memScoped {
        val buffer = allocArray<ByteVar>(128)
        val length = alloc<ULongVar>()
        length.value = 128uL
        if (sysctlbyname("kern.bootsessionuuid", buffer, length.ptr, null, 0uL) == 0) {
            buffer.toKString().takeIf { it.isNotEmpty() }
        } else {
            null
        }
    }

    override fun bootId(): String? = identity
}
