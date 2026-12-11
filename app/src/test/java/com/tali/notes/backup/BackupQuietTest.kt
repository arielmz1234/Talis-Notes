package com.tali.notes.backup

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** A backup that can't reach Drive for a moment retries quietly; only a day of failing turns red. */
class BackupQuietTest {
  private val day = 24 * 60 * 60 * 1000L

  @Test fun aRecentBackupKeepsABlipQuiet() {
    val now = 10 * day
    assertFalse(DriveBackup.stale(now - 5 * 60 * 1000L, now))
    assertFalse(DriveBackup.stale(now - day + 1000L, now))
  }

  @Test fun aDayWithoutABackupOrNeverOneSaysSo() {
    val now = 10 * day
    assertTrue(DriveBackup.stale(now - day - 1000L, now))
    assertTrue(DriveBackup.stale(0L, now))
  }
}
