package net.alexredby.pztoolkitjavapatches.performance

import java.security.MessageDigest
import java.util.HexFormat

/** First draw of a native SaucedCarts mesh. See CartShoppingLayoutChecks for calibration. */
internal object CartShoppingLayout {
    // The first heap buffer views can load NIO classes on the render thread.
    private fun putLittleEndian(bytes: ByteArray, offset: Int, bits: Int) {
        bytes[offset] = bits.toByte()
        bytes[offset + 1] = (bits ushr 8).toByte()
        bytes[offset + 2] = (bits ushr 16).toByte()
        bytes[offset + 3] = (bits ushr 24).toByte()
    }

    // The existing position-set hash ignores order, split vertices and triangulation. A draw
    // range requires the *exact* ordered xyz and indices, including the body and all duplicates.
    fun match(xyz: FloatArray, elements: IntArray): Array<IntArray>? {
        val expected =
            when {
                elements.size == 14634 && xyz.size == 5938 * 3 ->
                    "50b70909223c7670474330201f80a52a97bf8fc0ae9ff2f65598c5a3012e06c1"
                elements.size == 15690 && xyz.size == 6362 * 3 ->
                    "b52c5691ab81e1c9d332ab85690b51b187d0300432025d6071016701a7717540"
                elements.size == 16290 && xyz.size == 6622 * 3 ->
                    "29e253a35428b1f987750ee56a0bd0c7ee7744ed2ce700768722f19c1b190aec"
                elements.size == 19164 && xyz.size == 7328 * 3 ->
                    "cf59d573453e865a81637873c643cb7670e3ba210c7a00f83f1d07b10146f6a9"
                elements.size == 20220 && xyz.size == 7752 * 3 ->
                    "51aaee242a7d9aaae4c39e8e8f08f2ad7c55edeed7d4305450d9b6572f40aa70"
                elements.size == 20820 && xyz.size == 8012 * 3 ->
                    "a1b806911ac372744a48e7355d16d73fc1c828aeabdf6189b016326b2946f3e5"
                else -> return null
            }
        // Hash packed float32 positions followed by int32 indices, reusing one scratch buffer.
        val positionsSize = xyz.size * Float.SIZE_BYTES
        val indicesSize = elements.size * Int.SIZE_BYTES
        val bytes = ByteArray(maxOf(positionsSize, indicesSize))
        val digest = MessageDigest.getInstance("SHA-256")
        for (i in xyz.indices) putLittleEndian(bytes, i * Float.SIZE_BYTES, xyz[i].toRawBits())
        digest.update(bytes, 0, positionsSize)
        for (i in elements.indices) putLittleEndian(bytes, i * Int.SIZE_BYTES, elements[i])
        digest.update(bytes, 0, indicesSize)
        if (HexFormat.of().formatHex(digest.digest()) != expected) return null

        // Original [first index, count, part] from the full geometry check. The supported
        // fill levels and torch variants differ only in the length of the final body run.
        return arrayOf(
            intArrayOf(0, 2193, 0),
            intArrayOf(2193, 18, 5),
            intArrayOf(2211, 42, 0),
            intArrayOf(2253, 18, 6),
            intArrayOf(2271, 10125, 0),
            intArrayOf(12396, 42, 5),
            intArrayOf(12438, 282, 1),
            intArrayOf(12720, 6, 2),
            intArrayOf(12726, 90, 1),
            intArrayOf(12816, 276, 2),
            intArrayOf(13092, 6, 3),
            intArrayOf(13098, 90, 2),
            intArrayOf(13188, 276, 3),
            intArrayOf(13464, 6, 4),
            intArrayOf(13470, 90, 3),
            intArrayOf(13560, 366, 4),
            intArrayOf(13926, 102, 0),
            intArrayOf(14028, 42, 6),
            intArrayOf(14070, elements.size - 14070, 0),
        )
    }
}
