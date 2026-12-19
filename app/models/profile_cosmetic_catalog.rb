# frozen_string_literal: true

class ProfileCosmeticCatalog
  PLUGIN_NAME = "discourse-profile-cosmetics"
  STORE_KEY = "catalog_items_v1"

  SLOTS = %w[avatar_frame name_plate card_effect card_banner].freeze
  EXTRA_KEYS = %w[dpc_card_color dpc_status_text].freeze
  FIELD_KEYS = (SLOTS.map { |slot| "dpc_#{slot}" } + EXTRA_KEYS).freeze

  def self.all_items
    raw = PluginStore.get(PLUGIN_NAME, STORE_KEY)
    return [] unless raw.is_a?(Array)

    raw.map do |item|
      {
        "id" => item["id"].to_s,
        "slot" => item["slot"].to_s,
        "name" => item["name"].to_s,
        "url" => item["url"].to_s,
        "category" => item["category"].to_s.strip
      }
    end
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
