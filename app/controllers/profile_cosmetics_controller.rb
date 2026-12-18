# frozen_string_literal: true

class ProfileCosmeticsController < ::ApplicationController
  requires_plugin ProfileCosmeticCatalog::PLUGIN_NAME
  before_action :ensure_logged_in

  def catalog
    metrics = ProfileCosmeticCatalog.user_metrics(current_user)
    items =
      ProfileCosmeticCatalog.all_items.map do |item|
        item.merge(
          "unlocked" => ProfileCosmeticCatalog.unlocked_for?(item, metrics),
          "unlock_label" => ProfileCosmeticCatalog.unlock_label(item)
        )
      end

    cf = ProfileCosmeticCatalog.raw_fields_for_user(current_user)

    render_json_dump(
      items: items,
      metrics: metrics,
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

  def update_selection
    metrics = ProfileCosmeticCatalog.user_metrics(current_user)
    items_by_id = ProfileCosmeticCatalog.all_items.index_by { |i| i["id"].to_s }

    ProfileCosmeticCatalog::SLOTS.each do |slot|
      next unless params.key?(slot)

      raw = params[slot].to_s.strip
      field_key = "dpc_#{slot}"

      if raw.blank?
        current_user.custom_fields.delete(field_key)
      elsif raw.start_with?("custom:")
        unless SiteSetting.profile_cosmetics_allow_custom_urls
          return render_json_error("Les URLs personnalisées sont désactivées.", status: 403)
        end

        url = raw.delete_prefix("custom:").strip
        unless ProfileCosmeticCatalog.safe_url?(url)
          return render_json_error("URL d'image invalide (utilisez https:// ou /uploads/...).", status: 422)
        end

        current_user.custom_fields[field_key] = "custom:#{url}"
      else
        item = items_by_id[raw]
        return render_json_error("Cosmétique introuvable.", status: 404) if item.blank? || item["slot"] != slot

        unless ProfileCosmeticCatalog.unlocked_for?(item, metrics)
          return render_json_error("Ce cosmétique n'est pas encore débloqué.", status: 403)
        end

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
    unlock_type = params[:unlock_type].to_s
    threshold = params[:unlock_threshold].to_i

    return render_json_error("Emplacement invalide.", status: 422) unless ProfileCosmeticCatalog::SLOTS.include?(slot)
    return render_json_error("Nom requis.", status: 422) if name.blank?
    return render_json_error("URL invalide.", status: 422) unless ProfileCosmeticCatalog.safe_url?(url)
    return render_json_error("Condition invalide.", status: 422) unless ProfileCosmeticCatalog::UNLOCK_TYPES.include?(unlock_type)

    items = ProfileCosmeticCatalog.all_items
    new_item = {
      "id" => SecureRandom.hex(6),
      "slot" => slot,
      "name" => name.truncate(60),
      "url" => url,
      "unlock_type" => unlock_type,
      "unlock_threshold" => threshold.clamp(0, 10_000)
    }

    items << new_item
    ProfileCosmeticCatalog.save_items!(items)
    render_json_dump(item: new_item)
  end

  def destroy_item
    guardian.ensure_is_staff!

    items = ProfileCosmeticCatalog.all_items.reject { |i| i["id"].to_s == params[:id].to_s }
    ProfileCosmeticCatalog.save_items!(items)
    render_json_dump(success: true)
  end
end
