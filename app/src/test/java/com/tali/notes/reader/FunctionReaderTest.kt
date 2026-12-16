package com.tali.notes.reader

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Photos of functions read from start to end. The iPad app's tests read the same ones. */
class FunctionReaderTest {
  private class Case(val says: String, val picture: Grey)

  private fun cases(bytes: ByteArray): List<Case> {
    val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    return List(b.int) {
      val w = b.int
      val h = b.int
      val text = ByteArray(b.int).also { b.get(it) }.decodeToString()
      Case(text, Grey(FloatArray(w * h) { (b.get().toInt() and 0xff).toFloat() }, w, h))
    }
  }

  @Test
  fun readsPhotosOfFunctions() {
    val reader = FunctionReader(FunctionNet(File("src/main/assets/function-reader.bin").readBytes()))
    for (c in cases(File("../testdata/functions.cases").readBytes())) assertEquals(c.says, reader.read(c.picture))
  }

  /** How it does on many photos: run by hand, with READER_CASES naming the file and READER_NET the network. */
  @Test
  fun manyPhotos() {
    val file = System.getenv("READER_CASES")
    assumeTrue(file != null)
    val reader = FunctionReader(FunctionNet(File(System.getenv("READER_NET")!!).readBytes()))
    val all = cases(File(file!!).readBytes())
    val start = System.nanoTime()
    val wrong = all.mapNotNull { c -> reader.read(c.picture).let { if (it == c.says.replace(Regex("^[gh]\\(x\\)="), "f(x)=")) null else "${c.says}\n   $it" } }
    File("build/reader.txt").writeText("right ${all.size - wrong.size} of ${all.size}, ${(System.nanoTime() - start) / 1_000_000 / all.size} ms each\n" + wrong.joinToString("\n"))
    assertTrue(all.isNotEmpty())
  }
}
