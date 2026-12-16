package dev.gocryptor.app.video

/** JNI bridge into the same libgocryptfs.so the Dart side uses over FFI. */
object GocryptfsNative {
    init {
        System.loadLibrary("gocryptor_jni")
    }

    external fun openFile(sessionId: Int, path: ByteArray): Int
    external fun read(sessionId: Int, handle: Int, offset: Long, buffer: ByteArray, length: Int): Int
    external fun closeFile(sessionId: Int, handle: Int)
    external fun fileSize(sessionId: Int, path: ByteArray): Long
    external fun exists(sessionId: Int, path: ByteArray): Boolean
    external fun createFile(sessionId: Int, path: ByteArray, mode: Int): Int
    external fun write(sessionId: Int, handle: Int, offset: Long, buffer: ByteArray, length: Int): Int
    external fun unlink(sessionId: Int, path: ByteArray): Int
}
