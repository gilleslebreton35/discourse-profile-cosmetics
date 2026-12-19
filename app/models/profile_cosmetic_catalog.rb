# frozen_string_literal: true

class ProfileCosmeticCatalog
  PLUGIN_NAME = "discourse-profile-cosmetics"
  STORE_KEY = "catalog_items_v1"

  SLOTS = %w[avatar_frame name_plate card_effect card_banner].freeze
  EXTRA_KEYS = %w[dpc_card_color dpc_status_text].freeze
  FIELD_KEYS = (SLOTS.map { |slot| "dpc_#{slot}" } + EXTRA_KEYS).freeze

  BUILTIN_PRESETS = [
    # Cadres d'avatar
    { "id" => "preset:frame-fire", "slot" => "avatar_frame", "name" => "Anneau de feu", "category" => "Feu", "preset_key" => "frame-fire", "is_preset" => true, "url" => "" },
    { "id" => "preset:frame-energy", "slot" => "avatar_frame", "name" => "Arc d'énergie", "category" => "Néon", "preset_key" => "frame-energy", "is_preset" => true, "url" => "" },
    { "id" => "preset:frame-gold", "slot" => "avatar_frame", "name" => "Or légendaire", "category" => "Or", "preset_key" => "frame-gold", "is_preset" => true, "url" => "" },
    { "id" => "preset:frame-rainbow", "slot" => "avatar_frame", "name" => "Prisme cyber", "category" => "Néon", "preset_key" => "frame-rainbow", "is_preset" => true, "url" => "" },
    { "id" => "preset:frame-emerald", "slot" => "avatar_frame", "name" => "Aura émeraude", "category" => "Nature", "preset_key" => "frame-emerald", "is_preset" => true, "url" => "" },
    { "id" => "preset:frame-cosmos", "slot" => "avatar_frame", "name" => "Orbite cosmique", "category" => "Cosmique", "preset_key" => "frame-cosmos", "is_preset" => true, "url" => "" },

    # Plaques de pseudo
    { "id" => "preset:plate-gold", "slot" => "name_plate", "name" => "Reflet d'or", "category" => "Or", "preset_key" => "plate-gold", "is_preset" => true, "url" => "" },
    { "id" => "preset:plate-fire", "slot" => "name_plate", "name" => "Braises ardentes", "category" => "Feu", "preset_key" => "plate-fire", "is_preset" => true, "url" => "" },
    { "id" => "preset:plate-cyber", "slot" => "name_plate", "name" => "Néon cyber", "category" => "Néon", "preset_key" => "plate-cyber", "is_preset" => true, "url" => "" },
    { "id" => "preset:plate-aurora", "slot" => "name_plate", "name" => "Aurore boréale", "category" => "Nature", "preset_key" => "plate-aurora", "is_preset" => true, "url" => "" },
    { "id" => "preset:plate-cosmos", "slot" => "name_plate", "name" => "Nébuleuse", "category" => "Cosmique", "preset_key" => "plate-cosmos", "is_preset" => true, "url" => "" },

    # Bannières
    { "id" => "preset:banner-aurora", "slot" => "card_banner", "name" => "Aurore émeraude", "category" => "Nature", "preset_key" => "banner-aurora", "is_preset" => true, "url" => "" },
    { "id" => "preset:banner-tavern", "slot" => "card_banner", "name" => "Taverne ambrée", "category" => "Or", "preset_key" => "banner-tavern", "is_preset" => true, "url" => "" },
    { "id" => "preset:banner-cosmos", "slot" => "card_banner", "name" => "Ciel cosmique", "category" => "Cosmique", "preset_key" => "banner-cosmos", "is_preset" => true, "url" => "" },
    { "id" => "preset:banner-cyber", "slot" => "card_banner", "name" => "Vague néon", "category" => "Néon", "preset_key" => "banner-cyber", "is_preset" => true, "url" => "" },

    # Effets de carte
    { "id" => "preset:effect-stars", "slot" => "card_effect", "name" => "Pluie d'étoiles", "category" => "Cosmique", "preset_key" => "effect-stars", "is_preset" => true, "url" => "" },
    { "id" => "preset:effect-embers", "slot" => "card_effect", "name" => "Étincelles montantes", "category" => "Feu", "preset_key" => "effect-embers", "is_preset" => true, "url" => "" },
    { "id" => "preset:effect-glow", "slot" => "card_effect", "name" => "Bordure vivante", "category" => "Néon", "preset_key" => "effect-glow", "is_preset" => true, "url" => "" }
  ].freeze

  BUILTIN_PRESETS_BY_ID = BUILTIN_PRESETS.index_by { |p| p["id"] }.freeze

  def self.preset_by_id(id)
    BUILTIN_PRESETS_BY_ID[id.to_s]
  end

  def self.all_items
    raw = PluginStore.get(PLUGIN_NAME, STORE_KEY)
    return [] unless raw.is_a?(Array)

    raw.map do |item|
      {
        "id" => item["id"].to_s,
        "slot" => item["slot"].to_s,
        "name" => item["name"].to_s,
        "url" => item["url"].to_s,
        "category" => item["category"].to_s.strip,
        "is_preset" => false
      }
    end
  end

  def self.catalog_for_client
    BUILTIN_PRESETS + all_items
  end

  def self.save_items!(items)
    cleaned = items.reject { |i| i["is_preset"] }
    PluginStore.set(PLUGIN_NAME, STORE_KEY, cleaned)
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
        val.present? && !val.start_with?("custom:", "preset:")
      end

    items_by_id = needs_catalog ? all_items.index_by { |i| i["id"].to_s } : {}

    result = {}
    SLOTS.each do |slot|
      val = cf["dpc_#{slot}"].to_s.strip
      next if val.blank?

      if val.start_with?("preset:")
        preset = preset_by_id(val)
        result[slot] = preset["id"] if preset.present? && preset["slot"] == slot
      elsif val.start_with?("custom:")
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
