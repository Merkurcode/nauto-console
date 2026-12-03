# frozen_string_literal: true

# Tracks the health status Whapi reports for a channel and alerts once when it
# stops working (waiting for a QR scan, or reported with a reason such as
# "banned") and once when it gets its WhatsApp session back (AUTH).
class Whatsapp::WhapiChannelHealthService
  PANEL_URL = 'https://panel.whapi.cloud'

  pattr_initialize [:channel_id!, :status!, :reason]

  def perform
    if status == 'AUTH'
      notify_reconnect if Redis::Alfred.delete(redis_key).positive?
    elsif status == 'QR' || reason.present?
      notify_disconnect if Redis::Alfred.set(redis_key, Time.current.to_i, nx: true)
    end
  end

  private

  def notify_disconnect
    Rails.logger.warn "[WHAPI CHANNEL] #{channel_id} disconnected (#{reason || status})"
    AdministratorNotifications::ChannelNotificationsMailer.whapi_channel_disconnect(channel_id, reason).deliver_later
    Alerts::TeamsNotifier.new(
      title: "WhatsApp number disconnected from Whapi (#{channel_id})",
      text: "#{disconnect_detail} Messages and WhatsApp groups that depend on this number will fail until it is linked again.",
      action_url: PANEL_URL
    ).perform
  end

  def disconnect_detail
    return "Whapi reports the channel as \"#{reason}\"." if reason.present?

    'The channel lost its WhatsApp session and is waiting for a QR scan.'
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
