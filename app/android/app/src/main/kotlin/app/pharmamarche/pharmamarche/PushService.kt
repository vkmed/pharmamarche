package app.pharmamarche.pharmamarche

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * With the app closed Android shows the server's notification by itself; with
 * it open the message comes here, and is shown the same way (at the top).
 */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val n = message.notification ?: return
        show(this, n.title ?: "PharmaMarché", n.body ?: "")
    }

    // the app gives the new token to the server the next time it opens
    override fun onNewToken(token: String) {}

    companion object {
        const val CHANNEL = "pm"

        fun channel(ctx: Context) {
            val m = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && m.getNotificationChannel(CHANNEL) == null) {
                m.createNotificationChannel(NotificationChannel(CHANNEL, "إشعارات PharmaMarché", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "اللوائح الجديدة، المفضلة، والطلبيات"
                })
            }
        }

        fun show(ctx: Context, title: String, body: String) {
            channel(ctx)
            val open = PendingIntent.getActivity(
                ctx, 1,
                Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val n = NotificationCompat.Builder(ctx, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_pm)
                .setColor(0xFF3B6CF6.toInt())
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(open)
                .build()
            (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify((System.currentTimeMillis() % 100000).toInt(), n)
        }
    }
}
