# frozen_string_literal: true

class ProfileCosmeticCatalog
  PLUGIN_NAME = "discourse-profile-cosmetics"
  STORE_KEY = "catalog_items_v1"

  SLOTS = %w[avatar_frame name_plate card_effect card_banner].freeze
  EXTRA_KEYS = %w[dpc_card_color dpc_status_text].freeze
  FIELD_KEYS = (SLOTS.map { |slot| "dpc_#{slot}" } + EXTRA_KEYS).freeze
  UNLOCK_TYPES = %w[free staff games_played victories records].freeze

  def self.all_items
    raw = PluginStore.get(PLUGIN_NAME, STORE_KEY)
    raw.is_a?(Array) ? raw : []
  end

  def self.save_items!(items)
    PluginStore.set(PLUGIN_NAME, STORE_KEY, items)
  end

  def self.safe_url?(url)
    str = url.to_s.strip
    return false if str.blank?
    return false unless str.match?(/\A(https?:\/\/|\/uploads\/)/i)
    return false if str.match?(/["'()\s\\]/)

    true
  end

  def self.safe_hex_color?(color)
    color.to_s.strip.match?(/\A#[0-9a-fA-F]{6}\z/)
  end

  def self.raw_fields_for_user(user)
    return {} if user.blank? || user.id.blank?

    cf = user.custom_fields
    return {} if cf.nil?

    if defined?(::HasCustomFields::PreloadedProxy) &&
         cf.is_a?(::HasCustomFields::PreloadedProxy)
      return ::UserCustomField.where(user_id: user.id, name: FIELD_KEYS).pluck(:name, :value).to_h
    end

    FIELD_KEYS.each_with_object({}) { |key, hash| hash[key] = cf[key] }
  rescue ::HasCustomFields::NotPreloadedError
    ::UserCustomField.where(user_id: user.id, name: FIELD_KEYS).pluck(:name, :value).to_h
  end

  def self.user_metrics(user)
    metrics = {
      is_staff: user.staff?,
      games_played: 0,
      victories: 0,
      records: 0
    }

    if defined?(::GameScoreEntry)
      stats = ::GameScoreEntry.stats_for_user(user, Guardian.new(user))
      if stats.present?
        metrics[:games_played] = stats[:total_entries].to_i
        metrics[:victories] = stats[:victories_count].to_i
        metrics[:records] = stats[:records_count].to_i
      end
    end

    metrics
  end

  def self.unlocked_for?(item, metrics)
    return true if metrics[:is_staff]

    type = item["unlock_type"].to_s
    threshold = item["unlock_threshold"].to_i

    case type
    when "free", ""
      true
    when "staff"
      metrics[:is_staff]
    when "games_played"
      metrics[:games_played] >= threshold
    when "victories"
      metrics[:victories] >= threshold
    when "records"
      metrics[:records] >= threshold
    else
      true
    end
  end

  def self.unlock_label(item)
    type = item["unlock_type"].to_s
    n = item["unlock_threshold"].to_i

    case type
    when "staff"
      "Réservé au staff"
    when "games_played"
      "Débloqué à #{n} partie#{n > 1 ? 's' : ''}"
    when "victories"
      "Débloqué à #{n} victoire#{n > 1 ? 's' : ''}"
    when "records"
      "Débloqué à #{n} record#{n > 1 ? 's' : ''} #1"
    else
      "Libre"
    end
  end

  def self.resolved_for_user(user)
    return nil if user.blank?

    cf = raw_fields_for_user(user)
    return nil if cf.values.all?(&:blank?)

    needs_catalog =
      SLOTS.any? do |slot|
        val = cf["dpc_#{slot}"].to_s.strip
        val.present? && !val.start_with?("custom:")
      end

    items_by_id = needs_catalog ? all_items.index_by { |i| i["id"].to_s } : {}

    result = {}
    SLOTS.each do |slot|
      val = cf["dpc_#{slot}"].to_s.strip
      next if val.blank?

      if val.start_with?("custom:")
        url = val.delete_prefix("custom:").strip
        result[slot] = url if SiteSetting.profile_cosmetics_allow_custom_urls && safe_url?(url)
      elsif items_by_id[val]
        result[slot] = items_by_id[val]["url"]
      end
    end

    card_color = cf["dpc_card_color"].to_s.strip
    result["card_color"] = card_color if safe_hex_color?(card_color)

    status_text = cf["dpc_status_text"].to_s.strip.truncate(40)
    result["status_text"] = status_text if status_text.present?

    result.presence
  end
end
