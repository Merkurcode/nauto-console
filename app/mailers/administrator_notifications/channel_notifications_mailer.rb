class AdministratorNotifications::ChannelNotificationsMailer < AdministratorNotifications::BaseMailer
  def facebook_disconnect(inbox)
    subject = 'Your Facebook page connection has expired'
    send_notification(subject, action_url: inbox_url(inbox))
  end

  def instagram_disconnect(inbox)
    subject = 'Your Instagram connection has expired'
    send_notification(subject, action_url: inbox_url(inbox))
  end

  def tiktok_disconnect(inbox)
    subject = 'Your TikTok connection has expired'
    send_notification(subject, action_url: inbox_url(inbox))
  end

  def whatsapp_disconnect(inbox)
    subject = 'Your Whatsapp connection has expired'
    send_notification(subject, action_url: inbox_url(inbox))
  end

  def email_disconnect(inbox)
    subject = 'Your email inbox has been disconnected. Please update the credentials for SMTP/IMAP'
    send_notification(subject, action_url: inbox_url(inbox))
  end

  def whapi_channel_disconnect(channel_id, reason = nil)
    send_whapi_channel_notification("WhatsApp number disconnected from Whapi (#{channel_id})", channel_id, reason)
  end

  def whapi_channel_reconnect(channel_id)
    send_whapi_channel_notification("WhatsApp number reconnected to Whapi (#{channel_id})", channel_id)
  end

  private

  def send_whapi_channel_notification(subject, channel_id, reason = nil)
    recipients = ENV.fetch('WHAPI_ALERT_EMAILS', '').split(',').map(&:strip)
    return if recipients.blank?

    send_notification(subject, to: recipients, action_url: Whatsapp::WhapiChannelHealthService::PANEL_URL,
                               meta: { 'channel_id' => channel_id, 'reason' => reason })
  end
end
