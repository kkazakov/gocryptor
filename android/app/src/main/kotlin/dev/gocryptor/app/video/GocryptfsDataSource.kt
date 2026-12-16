package dev.gocryptor.app.video

import android.media.MediaDataSource
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.io.IOException

/** Media3 DataSource that reads and decrypts bytes on demand straight from libgocryptfs. */
@UnstableApi
class GocryptfsDataSource(
    private val sessionId: Int,
    private val path: String,
) : DataSource {
    private var handle = -1
    private var fileSize = 0L
    private var position = 0L
    private var bytesRemaining = 0L
    private var uri: Uri? = null

    override fun addTransferListener(transferListener: TransferListener) {
        // Local decryption never reports transfer progress.
    }

    override fun getUri(): Uri? = uri

    override fun open(dataSpec: DataSpec): Long {
        uri = dataSpec.uri
        fileSize = GocryptfsNative.fileSize(sessionId, path.toByteArray(Charsets.UTF_8))
        if (fileSize < 0) throw IOException("Cannot stat encrypted file")
        handle = GocryptfsNative.openFile(sessionId, path.toByteArray(Charsets.UTF_8))
        if (handle < 0) throw IOException("Cannot open encrypted file")
        position = dataSpec.position
        if (position > fileSize) {
            bytesRemaining = 0
            return 0
        }
        bytesRemaining = if (dataSpec.length != C.LENGTH_UNSET.toLong()) {
            minOf(dataSpec.length, fileSize - position)
        } else {
            fileSize - position
        }
        return bytesRemaining
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (bytesRemaining == 0L) return C.RESULT_END_OF_INPUT
        val want = minOf(length.toLong(), bytesRemaining).toInt()
        val chunk = ByteArray(want)
        val read = GocryptfsNative.read(sessionId, handle, position, chunk, want)
        if (read < 0) throw IOException("Decryption read failed")
        if (read == 0) return C.RESULT_END_OF_INPUT
        System.arraycopy(chunk, 0, buffer, offset, read)
        position += read
        bytesRemaining -= read
        return read
    }

    override fun close() {
        val h = handle
        if (h >= 0) {
            handle = -1
            GocryptfsNative.closeFile(sessionId, h)
        }
    }

    class Factory(private val sessionId: Int, private val path: String) : DataSource.Factory {
        override fun createDataSource(): DataSource = GocryptfsDataSource(sessionId, path)
    }
}

/** MediaDataSource adapter used only to probe a video's duration with MediaExtractor. */
class GocryptfsMediaDataSource(sessionId: Int, path: String) : MediaDataSource() {
    private val sessionId = sessionId
    private val pathBytes = path.toByteArray(Charsets.UTF_8)
    private val size = GocryptfsNative.fileSize(sessionId, pathBytes)
    private var handle = -1

    override fun getSize(): Long = if (size > 0) size else -1L

    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (this.size <= 0 || position >= this.size) return -1
        val want = minOf(size.toLong(), this.size - position).toInt()
        if (want <= 0) return -1
        if (handle < 0) {
            handle = GocryptfsNative.openFile(sessionId, pathBytes)
            if (handle < 0) return -1
        }
        val chunk = ByteArray(want)
        val read = GocryptfsNative.read(sessionId, handle, position, chunk, want)
        if (read <= 0) return -1
        System.arraycopy(chunk, 0, buffer, offset, read)
        return read
    }

    override fun close() {
        val h = handle
        if (h >= 0) {
            handle = -1
            GocryptfsNative.closeFile(sessionId, h)
        }
    }
}
