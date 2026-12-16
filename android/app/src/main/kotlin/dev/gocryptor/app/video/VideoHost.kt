package dev.gocryptor.app.video

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayOutputStream

/** Owns ExoPlayer instances for in-app video playback and the control channel. */
@UnstableApi
class VideoHost(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, CHANNEL)
    private val players = HashMap<String, ExoPlayer>()

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<String>("id") ?: ""
            when (call.method) {
                "play" -> {
                    players[id]?.play()
                    result.success(null)
                }
                "pause" -> {
                    players[id]?.pause()
                    result.success(null)
                }
                "seek" -> {
                    players[id]?.seekTo(call.argument<Number>("ms")?.toLong() ?: 0L)
                    result.success(null)
                }
                "setMuted" -> {
                    val muted = call.argument<Boolean>("muted") ?: false
                    players[id]?.volume = if (muted) 0f else 1f
                    result.success(null)
                }
                "getPosition" -> result.success(players[id]?.currentPosition ?: 0L)
                "dispose" -> {
                    players.remove(id)?.release()
                    result.success(null)
                }
                "probeVideoInfo" -> {
                    val sid = call.argument<Number>("sessionId")?.toInt() ?: -1
                    val path = call.argument<String>("path") ?: ""
                    if (sid < 0 || path.isEmpty()) {
                        result.success(mapOf("durationMs" to -1L, "thumbnail" to null))
                    } else {
                        Thread {
                            val info = probeVideoInfo(sid, path)
                            Handler(Looper.getMainLooper()).post { result.success(info) }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun register(id: String, player: ExoPlayer) {
        players[id] = player
    }

    fun dispose(id: String) {
        players.remove(id)?.release()
    }

    fun emit(event: Map<String, Any?>) {
        channel.invokeMethod("onVideoEvent", event)
    }

    companion object {
        const val CHANNEL = "dev.gocryptor.app/video"
        const val VIEW_TYPE = "dev.gocryptor.app/video_view"

        fun probeVideoInfo(sessionId: Int, path: String): Map<String, Any?> {
            val source = GocryptfsMediaDataSource(sessionId, path)
            val retriever = MediaMetadataRetriever()
            var durationMs = -1L
            var thumbnail: ByteArray? = null
            try {
                if (source.size > 0) {
                    retriever.setDataSource(source)
                    durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                        ?.toLongOrNull() ?: -1L
                    val frame: Bitmap? = retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    if (frame != null) {
                        val maxWidth = 320
                        val scale = minOf(1f, maxWidth.toFloat() / frame.width.toFloat())
                        val scaled = if (scale < 1f) {
                            Bitmap.createScaledBitmap(
                                frame,
                                maxOf(1, (frame.width * scale).toInt()),
                                maxOf(1, (frame.height * scale).toInt()),
                                true
                            )
                        } else {
                            frame
                        }
                        val out = ByteArrayOutputStream()
                        scaled.compress(Bitmap.CompressFormat.JPEG, 78, out)
                        thumbnail = out.toByteArray()
                        if (scaled !== frame) scaled.recycle()
                        frame.recycle()
                    }
                }
            } catch (e: Exception) {
                // Unsupported or corrupt video: caller still gets whatever was extracted.
            } finally {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
                source.close()
            }
            return mapOf("durationMs" to durationMs, "thumbnail" to thumbnail)
        }
    }
}

@UnstableApi
class VideoViewFactory(private val host: VideoHost) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return VideoPlatformView(context, host, args as Map<*, *>)
    }
}

@UnstableApi
class VideoPlatformView(
    context: Context,
    private val host: VideoHost,
    params: Map<*, *>,
) : PlatformView, Player.Listener {
    private val id = params["id"] as String
    private val sessionId = (params["sessionId"] as Number).toInt()
    private val path = params["path"] as String
    private val loop = params["loop"] as? Boolean ?: false
    private val startMuted = params["muted"] as? Boolean ?: false
    private val player: ExoPlayer = ExoPlayer.Builder(context).build()
    private val playerView: PlayerView = PlayerView(context)

    init {
        playerView.useController = false
        playerView.setShutterBackgroundColor(android.graphics.Color.BLACK)
        playerView.setKeepContentOnPlayerReset(true)
        playerView.player = player
        player.repeatMode = if (loop) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        player.volume = if (startMuted) 0f else 1f
        val mediaSource = ProgressiveMediaSource.Factory(GocryptfsDataSource.Factory(sessionId, path))
            .createMediaSource(MediaItem.fromUri(Uri.parse("gocryptfs://vault/" + Uri.encode(path))))
        player.setMediaSource(mediaSource)
        player.addListener(this)
        player.prepare()
        host.register(id, player)
    }

    override fun getView(): View = playerView

    override fun onPlaybackStateChanged(playbackState: Int) {
        when (playbackState) {
            Player.STATE_READY -> host.emit(
                mapOf(
                    "id" to id,
                    "type" to "ready",
                    "durationMs" to player.duration,
                    "playing" to player.isPlaying,
                    "width" to player.videoSize.width,
                    "height" to player.videoSize.height,
                )
            )
            Player.STATE_ENDED -> host.emit(mapOf("id" to id, "type" to "ended"))
            Player.STATE_BUFFERING -> host.emit(mapOf("id" to id, "type" to "buffering"))
        }
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        host.emit(mapOf("id" to id, "type" to "playing", "playing" to isPlaying))
    }

    override fun onPlayerError(error: PlaybackException) {
        host.emit(mapOf("id" to id, "type" to "error", "message" to (error.message ?: "Playback error")))
    }

    override fun dispose() {
        host.dispose(id)
    }
}
