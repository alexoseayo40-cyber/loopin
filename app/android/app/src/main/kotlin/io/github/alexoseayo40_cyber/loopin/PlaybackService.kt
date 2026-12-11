// Loopin — seguir sonando con la app en segundo plano
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Android para el audio de una app que no se ve a los pocos segundos. Mientras
// suena algo (loops, metrónomo, batería, canción) y se sale de la app, este
// servicio en primer plano la mantiene viva, con una notificación que dice
// qué suena y lleva «Parar». El audio lo sigue haciendo el motor de siempre:
// el servicio solo existe para que Android no lo corte.
//
// Tipos: «mediaPlayback» (suena) y «microphone» (la entrada sigue abierta: el
// motor la lee en cada bloque, y así se puede seguir grabando con la pantalla
// apagada). Android enseña el punto verde del micrófono mientras tanto.
package io.github.alexoseayo40_cyber.loopin

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.Process

class PlaybackService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            val listener = onStop
            if (listener != null) {
                // La app para el audio y, al ver que ya no suena nada, cierra el servicio
                listener()
            } else {
                // Ya no hay app que lo pare (Android cerró la pantalla de la app):
                // se cierra todo para que no se quede sonando sin forma de pararlo
                stopSelfAndQuit()
            }
            return START_NOT_STICKY
        }
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val stop = intent?.getStringExtra(EXTRA_STOP) ?: "Stop"
        val channelName = intent?.getStringExtra(EXTRA_CHANNEL) ?: "Loopin"
        val notification = buildNotification(text, stop, channelName)
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                startForeground(
                    NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK or
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                )
            } else if (Build.VERSION.SDK_INT >= 29) {
                startForeground(
                    NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            // Android no lo deja (raro: se arranca con la app aún a la vista).
            // Sin servicio el audio se cortará como antes de tener esto.
            stopSelf()
        }
        return START_NOT_STICKY
    }

    // Quitar la app de recientes con algo sonando: se cierra todo (lo grabado
    // ya se guardó al salir de la app)
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelfAndQuit()
    }

    private fun stopSelfAndQuit() {
        stopForegroundCompat()
        stopSelf()
        Process.killProcess(Process.myPid())
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun buildNotification(text: String, stop: String, channelName: String): Notification {
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        // Importancia baja: sin sonido ni vibración (el micrófono la grabaría)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, channelName, NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            }
        )
        // Tocarla vuelve a la app
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val stopIntent = PendingIntent.getService(
            this, 1,
            Intent(this, PlaybackService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle("Loopin")
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(Notification.Action.Builder(null, stop, stopIntent).build())
        if (Build.VERSION.SDK_INT >= 31) {
            // Que salga al momento (Android 12 puede retrasarla 10 s)
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    companion object {
        private const val CHANNEL_ID = "playback"
        private const val NOTIFICATION_ID = 1
        private const val ACTION_STOP = "io.github.alexoseayo40_cyber.loopin.STOP"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_STOP = "stop"
        private const val EXTRA_CHANNEL = "channel"

        /** Lo pone la actividad: «Parar» en la notificación (null si no hay app). */
        var onStop: (() -> Unit)? = null

        /** Arranca el servicio (se llama con la app aún a la vista: al salir de ella). */
        fun start(context: Context, text: String, stop: String, channel: String): Boolean = try {
            val intent = Intent(context, PlaybackService::class.java)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_STOP, stop)
                .putExtra(EXTRA_CHANNEL, channel)
            context.startForegroundService(intent)
            true
        } catch (e: Exception) {
            false
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, PlaybackService::class.java))
        }
    }
}
