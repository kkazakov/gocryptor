package dev.gocryptor.app.video

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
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
    private val views = HashMap<String, View>()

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
                "setZoom" -> {
                    val scale = (call.argument<Number>("scale")?.toFloat() ?: 1f).coerceIn(1f, 8f)
                    val tx = call.argument<Number>("tx")?.toFloat() ?: 0f
                    val ty = call.argument<Number>("ty")?.toFloat() ?: 0f
                    val view = views[id]
                    if (view != null) {
                        val density = view.resources.displayMetrics.density
                        val px = tx * density
                        val py = ty * density
                        view.post {
                            view.scaleX = scale
                            view.scaleY = scale
                            view.translationX = px
                            view.translationY = py
                        }
                    }
                    result.success(null)
                }
                "dispose" -> {
                    dispose(id)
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

    fun register(id: String, player: ExoPlayer, view: View) {
        players[id] = player
        views[id] = view
    }

    fun dispose(id: String) {
        views.remove(id)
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
    private val textureView = TextureView(context)
    private val aspectLayout = AspectFrameLayout(context)
    private val containerView = FrameLayout(context).apply {
        setBackgroundColor(Color.BLACK)
        clipChildren = true
        aspectLayout.addView(
            textureView,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        )
        addView(aspectLayout, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
    }

    init {
        player.setVideoTextureView(textureView)
        player.repeatMode = if (loop) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        player.volume = if (startMuted) 0f else 1f
        val mediaSource = ProgressiveMediaSource.Factory(GocryptfsDataSource.Factory(sessionId, path))
            .createMediaSource(MediaItem.fromUri(Uri.parse("gocryptfs://vault/" + Uri.encode(path))))
        player.setMediaSource(mediaSource)
        player.addListener(this)
        player.prepare()
        // Zoom the TextureView itself, not the root platform view: Flutter
        // manages the root view's layout/transform for platform views, and
        // scaling it directly can leave the embedded texture blank on some
        // devices. aspectLayout is full-screen, so scaling its child clips to
        // the screen rather than the video's aspect-fit box.
        host.register(id, player, textureView)
    }

    override fun getView(): View = containerView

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

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        if (videoSize.width > 0 && videoSize.height > 0) {
            aspectLayout.aspectRatio = videoSize.width * videoSize.pixelWidthHeightRatio / videoSize.height
            aspectLayout.requestLayout()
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

/** Centered fit layout so video keeps its aspect ratio inside the platform view. */
private class AspectFrameLayout(context: Context) : FrameLayout(context) {
    var aspectRatio: Float = 0f

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val w = MeasureSpec.getSize(widthMeasureSpec)
        val h = MeasureSpec.getSize(heightMeasureSpec)
        val child = getChildAt(0)
        if (child != null && w > 0 && h > 0) {
            var cw = w
            var ch = h
            if (aspectRatio > 0f) {
                ch = (w / aspectRatio).toInt()
                if (ch > h) {
                    ch = h
                    cw = (h * aspectRatio).toInt()
                }
            }
            child.measure(
                MeasureSpec.makeMeasureSpec(cw.coerceAtLeast(0), MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(ch.coerceAtLeast(0), MeasureSpec.EXACTLY)
            )
        }
        setMeasuredDimension(w, h)
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        val child = getChildAt(0) ?: return
        val cw = child.measuredWidth
        val ch = child.measuredHeight
        val l = ((right - left) - cw) / 2
        val t = ((bottom - top) - ch) / 2
        child.layout(l, t, l + cw, t + ch)
    }
}
