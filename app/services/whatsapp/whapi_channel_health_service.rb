# frozen_string_literal: true

# Tracks the health status Whapi reports for a channel and alerts once when it
# loses its WhatsApp session (QR) and once when it gets it back (AUTH).
class Whatsapp::WhapiChannelHealthService
  PANEL_URL = 'https://panel.whapi.cloud'

  pattr_initialize [:channel_id!, :status!]

  def perform
    case status
    when 'QR'
      notify_disconnect if Redis::Alfred.set(redis_key, Time.current.to_i, nx: true)
    when 'AUTH'
      notify_reconnect if Redis::Alfred.delete(redis_key).positive?
    end
  end

  private

  def notify_disconnect
    Rails.logger.warn "[WHAPI CHANNEL] #{channel_id} disconnected"
    AdministratorNotifications::ChannelNotificationsMailer.whapi_channel_disconnect(channel_id).deliver_later
    Alerts::TeamsNotifier.new(
      title: "WhatsApp number disconnected from Whapi (#{channel_id})",
      text: 'The channel lost its WhatsApp session and is waiting for a QR scan. ' \
            'Messages and WhatsApp groups that depend on this number will fail until it is linked again.',
      action_url: PANEL_URL
    ).perform
  end

  def notify_reconnect
    Rails.logger.info "[WHAPI CHANNEL] #{channel_id} reconnected"
    AdministratorNotifications::ChannelNotificationsMailer.whapi_channel_reconnect(channel_id).deliver_later
    Alerts::TeamsNotifier.new(
      title: "WhatsApp number reconnected to Whapi (#{channel_id})",
      text: 'The channel is linked to WhatsApp again.'
    ).perform
  end

  def redis_key
    format(Redis::Alfred::WHAPI_CHANNEL_DISCONNECTED, channel_id: channel_id)
  end
end
