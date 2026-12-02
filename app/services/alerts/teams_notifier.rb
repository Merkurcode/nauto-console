# frozen_string_literal: true

# Posts an internal alert to a Microsoft Teams channel through a Workflows incoming webhook.
class Alerts::TeamsNotifier
  pattr_initialize [:title!, :text!, :action_url]

  def perform
    webhook_url = ENV.fetch('TEAMS_ALERTS_WEBHOOK_URL', nil)
    return if webhook_url.blank?

    response = HTTParty.post(webhook_url, headers: { 'Content-Type' => 'application/json' }, body: payload.to_json, timeout: 10)
    Rails.logger.error "[TEAMS ALERT] Failed with #{response.code}: #{response.body}" unless response.success?
  end

  private

  def payload
    {
      type: 'message',
      attachments: [{ contentType: 'application/vnd.microsoft.card.adaptive', content: card }]
    }
  end

  def card
    {
      '$schema': 'http://adaptivecards.io/schemas/adaptive-card.json',
      type: 'AdaptiveCard',
      version: '1.4',
      body: [
        { type: 'TextBlock', text: title, weight: 'Bolder', size: 'Medium', wrap: true },
        { type: 'TextBlock', text: text, wrap: true }
      ],
      actions: action_url ? [{ type: 'Action.OpenUrl', title: 'Open', url: action_url }] : []
    }
  end
end
