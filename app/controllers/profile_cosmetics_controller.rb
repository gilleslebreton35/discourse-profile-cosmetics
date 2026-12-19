# frozen_string_literal: true

class ProfileCosmeticsController < ::ApplicationController
  requires_plugin ProfileCosmeticCatalog::PLUGIN_NAME
  before_action :ensure_logged_in

  ALLOWED_UPLOAD_EXTENSIONS = %w[gif webp png jpg jpeg].freeze

  def catalog
    cf = ProfileCosmeticCatalog.raw_fields_for_user(current_user)
    items = ProfileCosmeticCatalog.catalog_for_client

    render_json_dump(
      items: items,
      categories: ProfileCosmeticCatalog.categories_by_slot(items),
      allow_custom_urls: SiteSetting.profile_cosmetics_allow_custom_urls,
      is_staff: current_user.staff?,
      selection: {
        avatar_frame: cf["dpc_avatar_frame"].to_s,
        name_plate: cf["dpc_name_plate"].to_s,
        card_effect: cf["dpc_card_effect"].to_s,
        card_banner: cf["dpc_card_banner"].to_s,
        card_color: cf["dpc_card_color"].to_s,
        status_text: cf["dpc_status_text"].to_s
      }
    )
  end

  def upload
    unless SiteSetting.profile_cosmetics_allow_custom_urls || current_user.staff?
      return render_json_error("L'import de fichiers personnalisés est désactivé.", status: 403)
    end

    file = params[:file]
    unless file.respond_to?(:tempfile) && file.respond_to?(:original_filename)
      return render_json_error("Aucun fichier reçu.", status: 422)
    end

    ext = File.extname(file.original_filename.to_s).downcase.delete_prefix(".")
    unless ALLOWED_UPLOAD_EXTENSIONS.include?(ext)
      return render_json_error(
        "Format non supporté (utilisez GIF, WebP, PNG ou JPG).",
        status: 422
      )
    end

    max_kb = SiteSetting.profile_cosmetics_max_upload_kb.to_i.clamp(64, 10_240)
    if file.size.to_i > max_kb * 1024
      return render_json_error(
        "Fichier trop lourd (maximum #{max_kb} Ko).",
        status: 422
      )
    end

    upload =
      ::UploadCreator.new(
        file.tempfile,
        file.original_filename,
        type: "composer"
      ).create_for(current_user.id)

    if upload.errors.present? || !upload.persisted?
      return render_json_error(
        upload.errors.full_messages.presence&.join(", ") || "Échec de l'import du fichier.",
        status: 422
      )
    end

    if defined?(::UploadReference)
      ::UploadReference.ensure_exist!(upload_ids: [upload.id], target: current_user)
    end

    render_json_dump(url: upload.url, id: upload.id)
  end

  def update_selection
    items_by_id = ProfileCosmeticCatalog.all_items.index_by { |i| i["id"].to_s }

    ProfileCosmeticCatalog::SLOTS.each do |slot|
      next unless params.key?(slot)

      raw = params[slot].to_s.strip
      field_key = "dpc_#{slot}"

      if raw.blank?
        current_user.custom_fields.delete(field_key)
      elsif raw.start_with?("preset:")
        preset = ProfileCosmeticCatalog.preset_by_id(raw)
        return render_json_error("Effet intégré introuvable.", status: 404) if preset.blank? || preset["slot"] != slot

        current_user.custom_fields[field_key] = preset["id"]
      elsif raw.start_with?("custom:")
        unless SiteSetting.profile_cosmetics_allow_custom_urls
          return render_json_error("Les fichiers et URLs personnalisés sont désactivés.", status: 403)
        end

        url = raw.delete_prefix("custom:").strip
        unless ProfileCosmeticCatalog.safe_url?(url)
          return render_json_error("URL d'image invalide (utilisez https:// ou /uploads/...).", status: 422)
        end

        current_user.custom_fields[field_key] = "custom:#{url}"
      else
        item = items_by_id[raw]
        return render_json_error("Cosmétique introuvable.", status: 404) if item.blank? || item["slot"] != slot

        current_user.custom_fields[field_key] = item["id"]
      end
    end

    if params.key?(:card_color)
      raw_color = params[:card_color].to_s.strip
      if raw_color.blank?
        current_user.custom_fields.delete("dpc_card_color")
      elsif ProfileCosmeticCatalog.safe_hex_color?(raw_color)
        current_user.custom_fields["dpc_card_color"] = raw_color
      else
        return render_json_error("Couleur invalide (format attendu : #RRGGBB).", status: 422)
      end
    end

    if params.key?(:status_text)
      raw_status = params[:status_text].to_s.strip.gsub(/\s+/, " ")
      if raw_status.blank?
        current_user.custom_fields.delete("dpc_status_text")
      else
        current_user.custom_fields["dpc_status_text"] = raw_status.truncate(40)
      end
    end

    current_user.save_custom_fields(true)
    render_json_dump(success: true, resolved: ProfileCosmeticCatalog.resolved_for_user(current_user))
  end

  def create_item
    guardian.ensure_is_staff!

    slot = params[:slot].to_s
    name = params[:name].to_s.strip
    url = params[:url].to_s.strip
    category = ProfileCosmeticCatalog.clean_category_name(params[:category])

    return render_json_error("Emplacement invalide.", status: 422) unless ProfileCosmeticCatalog::SLOTS.include?(slot)
    return render_json_error("Nom requis.", status: 422) if name.blank?
    return render_json_error("URL invalide.", status: 422) unless ProfileCosmeticCatalog.safe_url?(url)

    ProfileCosmeticCatalog.create_category!(slot, category) if category.present?

    items = ProfileCosmeticCatalog.all_items
    new_item = {
      "id" => SecureRandom.hex(6),
      "slot" => slot,
      "name" => name.truncate(60),
      "url" => url,
      "category" => category
    }

    items << new_item
    ProfileCosmeticCatalog.save_items!(items)
    render_json_dump(item: new_item)
  end

  def update_item
    guardian.ensure_is_staff!

    id = params[:id].to_s
    items = ProfileCosmeticCatalog.all_items
    item = items.find { |i| i["id"].to_s == id }
    return render_json_error("Cosmétique introuvable.", status: 404) if item.blank?

    if params.key?(:name)
      clean_name = params[:name].to_s.strip
      return render_json_error("Nom requis.", status: 422) if clean_name.blank?

      item["name"] = clean_name.truncate(60)
    end

    if params.key?(:category)
      clean_cat = ProfileCosmeticCatalog.clean_category_name(params[:category])
      ProfileCosmeticCatalog.create_category!(item["slot"], clean_cat) if clean_cat.present?
      item["category"] = clean_cat
    end

    ProfileCosmeticCatalog.save_items!(items)
    render_json_dump(item: item)
  end

  def destroy_item
    guardian.ensure_is_staff!

    items = ProfileCosmeticCatalog.all_items.reject { |i| i["id"].to_s == params[:id].to_s }
    ProfileCosmeticCatalog.save_items!(items)
    render_json_dump(success: true)
  end

  def create_category
    guardian.ensure_is_staff!

    slot = params[:slot].to_s
    name = ProfileCosmeticCatalog.clean_category_name(params[:name])

    return render_json_error("Emplacement invalide.", status: 422) unless ProfileCosmeticCatalog::SLOTS.include?(slot)
    return render_json_error("Nom de catégorie requis.", status: 422) if name.blank?

    ProfileCosmeticCatalog.create_category!(slot, name)
    render_json_dump(success: true, name: name)
  end

  def rename_category
    guardian.ensure_is_staff!

    slot = params[:slot].to_s
    old_name = ProfileCosmeticCatalog.clean_category_name(params[:old_name])
    new_name = ProfileCosmeticCatalog.clean_category_name(params[:new_name])

    return render_json_error("Emplacement invalide.", status: 422) unless ProfileCosmeticCatalog::SLOTS.include?(slot)
    return render_json_error("Ancien nom et nouveau nom requis.", status: 422) if old_name.blank? || new_name.blank?

    ProfileCosmeticCatalog.rename_category!(slot, old_name, new_name)
    render_json_dump(success: true, old_name: old_name, new_name: new_name)
  end

  def destroy_category
    guardian.ensure_is_staff!

    slot = params[:slot].to_s
    name = ProfileCosmeticCatalog.clean_category_name(params[:name])

    return render_json_error("Emplacement invalide.", status: 422) unless ProfileCosmeticCatalog::SLOTS.include?(slot)
    return render_json_error("Nom de catégorie requis.", status: 422) if name.blank?

    ProfileCosmeticCatalog.delete_category!(slot, name)
    render_json_dump(success: true)
  end
end
