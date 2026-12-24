# frozen_string_literal: true

class ProfileCosmeticCatalog
  PLUGIN_NAME = "discourse-profile-cosmetics"
  STORE_KEY = "catalog_items_v1"
  STORE_CATEGORIES_KEY = "catalog_categories_v1"
  STORE_PRESET_CATS_KEY = "preset_categories_v1"

  CATALOG_ITEMS_CACHE_KEY = "dpc:all_items_v1"
  CATALOG_VERSION_CACHE_KEY = "dpc:catalog_ver_v1"
  EMPTY_CACHE_MARKER = "__dpc_empty__"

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

  def self.catalog_version
    Discourse.cache.fetch(CATALOG_VERSION_CACHE_KEY, expires_in: 1.day) { "1" }.to_s
  end

  def self.bump_catalog_version!
    Discourse.cache.delete(CATALOG_ITEMS_CACHE_KEY)
    Discourse.cache.write(CATALOG_VERSION_CACHE_KEY, SecureRandom.hex(6), expires_in: 1.day)
  end

  def self.user_cache_key(user_id)
    allow_custom = SiteSetting.profile_cosmetics_allow_custom_urls ? "1" : "0"
    "dpc:u:#{catalog_version}:#{allow_custom}:#{user_id}"
  end

  def self.clear_user_cache!(user_id)
    return if user_id.blank?

    ver = catalog_version
    Discourse.cache.delete("dpc:u:#{ver}:1:#{user_id}")
    Discourse.cache.delete("dpc:u:#{ver}:0:#{user_id}")
  end

  def self.clean_category_name(name)
    name.to_s.strip.gsub(/\s+/, " ").truncate(40)
  end

  def self.normalize_category_key(name)
    clean_category_name(name)
      .unicode_normalize(:nfd)
      .gsub(/\p{Mn}/, "")
      .downcase
  end

  def self.all_items(fresh: false)
    list =
      if fresh
        read_items_from_store
      else
        Discourse.cache.fetch(CATALOG_ITEMS_CACHE_KEY, expires_in: 15.minutes) do
          read_items_from_store
        end
      end

    list.map(&:dup)
  end

  def self.read_items_from_store
    raw = PluginStore.get(PLUGIN_NAME, STORE_KEY)
    return [] unless raw.is_a?(Array)

    raw.map do |item|
      {
        "id" => item["id"].to_s,
        "slot" => item["slot"].to_s,
        "name" => item["name"].to_s,
        "url" => item["url"].to_s,
        "category" => clean_category_name(item["category"]),
        "is_preset" => false
      }
    end
  end

  def self.stored_categories
    raw = PluginStore.get(PLUGIN_NAME, STORE_CATEGORIES_KEY)
    hash = raw.is_a?(Hash) ? raw : {}

    SLOTS.each_with_object({}) do |slot, acc|
      list = hash[slot].is_a?(Array) ? hash[slot] : []
      acc[slot] = list.map { |c| clean_category_name(c) }.reject(&:blank?)
    end
  end

  def self.save_stored_categories!(hash)
    PluginStore.set(PLUGIN_NAME, STORE_CATEGORIES_KEY, hash)
  end

  def self.preset_category_overrides
    raw = PluginStore.get(PLUGIN_NAME, STORE_PRESET_CATS_KEY)
    raw.is_a?(Hash) ? raw : {}
  end

  def self.save_preset_category_overrides!(hash)
    PluginStore.set(PLUGIN_NAME, STORE_PRESET_CATS_KEY, hash)
  end

  def self.presets_for_client
    overrides = preset_category_overrides
    BUILTIN_PRESETS.map do |preset|
      cat = overrides.key?(preset["id"]) ? overrides[preset["id"]].to_s : preset["category"]
      preset.merge("category" => clean_category_name(cat))
    end
  end

  def self.catalog_for_client
    presets_for_client + all_items
  end

  def self.categories_by_slot(items = catalog_for_client)
    saved = stored_categories

    SLOTS.each_with_object({}) do |slot, result|
      seen = {}

      saved[slot].each do |cat|
        key = normalize_category_key(cat)
        seen[key] ||= cat if key.present?
      end

      items.each do |item|
        next unless item["slot"] == slot

        cat = clean_category_name(item["category"])
        key = normalize_category_key(cat)
        seen[key] ||= cat if key.present?
      end

      result[slot] = seen.values.sort_by { |c| normalize_category_key(c) }
    end
  end

  def self.create_category!(slot, name)
    clean = clean_category_name(name)
    key = normalize_category_key(clean)
    return false if clean.blank?

    saved = stored_categories
    unless saved[slot].any? { |c| normalize_category_key(c) == key }
      saved[slot] << clean
      save_stored_categories!(saved)
    end

    clean
  end

  def self.rename_category!(slot, old_name, new_name)
    old_key = normalize_category_key(old_name)
    clean_new = clean_category_name(new_name)
    new_key = normalize_category_key(clean_new)
    return false if old_key.blank? || new_key.blank?

    saved = stored_categories
    saved[slot] = saved[slot].reject do |c|
      k = normalize_category_key(c)
      k == old_key || k == new_key
    end
    saved[slot] << clean_new
    save_stored_categories!(saved)

    items = all_items(fresh: true)
    changed_items = false
    items.each do |item|
      next unless item["slot"] == slot
      next unless normalize_category_key(item["category"]) == old_key

      item["category"] = clean_new
      changed_items = true
    end
    save_items!(items) if changed_items

    overrides = preset_category_overrides
    changed_presets = false
    BUILTIN_PRESETS.each do |preset|
      next unless preset["slot"] == slot

      current_cat = overrides.key?(preset["id"]) ? overrides[preset["id"]] : preset["category"]
      next unless normalize_category_key(current_cat) == old_key

      overrides[preset["id"]] = clean_new
      changed_presets = true
    end
    save_preset_category_overrides!(overrides) if changed_presets

    clean_new
  end

  def self.delete_category!(slot, name)
    target_key = normalize_category_key(name)
    return false if target_key.blank?

    saved = stored_categories
    saved[slot] = saved[slot].reject { |c| normalize_category_key(c) == target_key }
    save_stored_categories!(saved)

    items = all_items(fresh: true)
    changed_items = false
    items.each do |item|
      next unless item["slot"] == slot
      next unless normalize_category_key(item["category"]) == target_key

      item["category"] = ""
      changed_items = true
    end
    save_items!(items) if changed_items

    overrides = preset_category_overrides
    changed_presets = false
    BUILTIN_PRESETS.each do |preset|
      next unless preset["slot"] == slot

      current_cat = overrides.key?(preset["id"]) ? overrides[preset["id"]] : preset["category"]
      next unless normalize_category_key(current_cat) == target_key

      overrides[preset["id"]] = ""
      changed_presets = true
    end
    save_preset_category_overrides!(overrides) if changed_presets

    true
  end

  def self.upload_ids_for_urls(urls)
    local_urls = urls.map(&:to_s).select { |u| u.start_with?("/uploads/") }.uniq
    return [] if local_urls.empty?

    sha1s = local_urls.filter_map { |u| u[/([0-9a-f]{40})\.[a-z0-9]+\z/i, 1]&.downcase }.uniq
    scope = ::Upload.where(url: local_urls)
    scope = scope.or(::Upload.where(sha1: sha1s)) if sha1s.any?
    scope.pluck(:id).uniq
  end

  def self.sync_catalog_upload_references!(items = nil)
    return unless defined?(::UploadReference) && defined?(::PluginStoreRow)

    row = ::PluginStoreRow.find_by(plugin_name: PLUGIN_NAME, key: STORE_KEY)
    return if row.blank?

    items ||= all_items(fresh: true)
    ids = upload_ids_for_urls(items.map { |i| i["url"] })
    ::UploadReference.ensure_exist!(upload_ids: ids, target: row)
  rescue => e
    Rails.logger.warn(
      "[discourse-profile-cosmetics] Erreur sync UploadReference catalogue : #{e.message}"
    )
  end

  def self.sync_user_upload_references!(user)
    return unless defined?(::UploadReference) && user.present?

    slot_keys = SLOTS.map { |s| "dpc_#{s}" }
    ::UserCustomField.where(user_id: user.id, name: slot_keys).find_each do |ucf|
      val = ucf.value.to_s.strip
      urls = val.start_with?("custom:") ? [val.delete_prefix("custom:").strip] : []
      ids = upload_ids_for_urls(urls)
      ::UploadReference.ensure_exist!(upload_ids: ids, target: ucf)
    end
  rescue => e
    Rails.logger.warn(
      "[discourse-profile-cosmetics] Erreur sync UploadReference user : #{e.message}"
    )
  end

  def self.save_items!(items)
    cleaned = items.reject { |i| i["is_preset"] }
    PluginStore.set(PLUGIN_NAME, STORE_KEY, cleaned)
    sync_catalog_upload_references!(cleaned)
    bump_catalog_version!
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
    return nil if user.blank? || user.id.blank?

    cached =
      Discourse.cache.fetch(user_cache_key(user.id), expires_in: 15.minutes) do
        compute_resolved_for_user(user) || EMPTY_CACHE_MARKER
      end

    cached == EMPTY_CACHE_MARKER ? nil : cached
  end

  def self.compute_resolved_for_user(user)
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
