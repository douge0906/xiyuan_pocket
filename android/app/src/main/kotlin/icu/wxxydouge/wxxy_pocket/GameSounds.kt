package icu.wxxydouge.wxxy_pocket

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

// 两段短促的本地合成音，走游戏媒体通道，独立于键盘和系统点按音效。
internal class GameSounds {
    private val tracks = mutableMapOf<String, AudioTrack>()

    fun play(game: String?): Boolean {
        if (game == null || game !in setOf("gomoku", "ddz")) return false
        return try {
            val track = tracks.getOrPut(game) { create(game) }
            if (track.playState != AudioTrack.PLAYSTATE_STOPPED) track.stop()
            if (track.reloadStaticData() != AudioTrack.SUCCESS) {
                tracks.remove(game)?.release()
                return false
            }
            track.play()
            true
        } catch (_: RuntimeException) {
            tracks.remove(game)?.release()
            false
        }
    }

    private fun create(game: String): AudioTrack {
        val rate = 24000
        val data = ShortArray(rate * 16 / 100) { index ->
            val t = index.toDouble() / rate
            fun pulse(hz: Int, at: Double = 0.0): Double {
                val x = t - at
                if (x < 0) return 0.0
                return minOf(1.0, x / 0.002) * exp(-49 * x) * sin(2 * PI * hz * x)
            }
            val sample = if (game == "gomoku") pulse(740) + 0.38 * pulse(1310)
                         else 0.86 * pulse(580) + 0.76 * pulse(870, 0.044)
            (sample * 16000).toInt().toShort()
        }
        val track = AudioTrack(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build(),
            AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build(),
            data.size * 2, AudioTrack.MODE_STATIC, AudioManager.AUDIO_SESSION_ID_GENERATE)
        if (track.write(data, 0, data.size) != data.size) {
            track.release()
            error("Audio buffer unavailable")
        }
        return track
    }

    private var music: AudioTrack? = null

    fun stopMusic() {
        music?.release()
        music = null
    }

    fun clip(id: String?, pcm: ByteArray?, volume: Double?, loop: Boolean): Boolean {
        if (id == null || pcm == null || pcm.isEmpty() || pcm.size > 600000 || pcm.size % 2 != 0) return false
        if (loop) stopMusic()
        var candidate: AudioTrack? = null
        return try {
            val track = AudioTrack(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                    .setContentType(if (loop) AudioAttributes.CONTENT_TYPE_MUSIC else AudioAttributes.CONTENT_TYPE_SONIFICATION).build(),
                AudioFormat.Builder().setSampleRate(16000).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build(),
                pcm.size, AudioTrack.MODE_STATIC, AudioManager.AUDIO_SESSION_ID_GENERATE)
            candidate = track
            check(track.write(pcm, 0, pcm.size) == pcm.size)
            if (loop) check(track.setLoopPoints(0, pcm.size / 2, -1) == AudioTrack.SUCCESS)
            track.setVolume((volume ?: 0.4).coerceIn(0.0, 1.0).toFloat())
            track.play()
            if (loop) music = track else tracks.put("cue", track)?.release()
            true
        } catch (_: RuntimeException) {
            candidate?.release()
            false
        }
    }

    fun release() {
        stopMusic()
        tracks.values.forEach { it.release() }
        tracks.clear()
    }
}
