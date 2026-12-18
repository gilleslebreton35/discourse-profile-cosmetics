# name: discourse-profile-cosmetics
# about: Personnalisation animée des cartes profil et messages (cadres d'avatar, plaques de pseudo, effets) avec système de déblocage
# version: 1.0.0
# authors: Gilles

enabled_site_setting :profile_cosmetics_enabled
register_asset "stylesheets/common/profile-cosmetics.scss"

after_initialize do
  require_relative "app/models/profile_cosmetic_catalog"
  require_relative "app/controllers/profile_cosmetics_controller"

  register_user_custom_field_type("dpc_avatar_frame", :string)
  register_user_custom_field_type("dpc_name_plate", :string)
  register_user_custom_field_type("dpc_card_effect", :string)

  %i[user_card user].each do |serializer_name|
    add_to_serializer(serializer_name, :profile_cosmetics) do
      next nil unless SiteSetting.profile_cosmetics_enabled
      next nil unless object.is_a?(User)

      ::ProfileCosmeticCatalog.resolved_for_user(object)
    end
  end

  add_to_serializer(:post, :user_profile_cosmetics) do
    next nil unless SiteSetting.profile_cosmetics_enabled
    next nil unless SiteSetting.profile_cosmetics_show_in_posts
    next nil unless object.user.present?

    ::ProfileCosmeticCatalog.resolved_for_user(object.user)
  end

  Discourse::Application.routes.append do
    get "/profile-cosmetics/catalog" => "profile_cosmetics#catalog"
    put "/profile-cosmetics/selection" => "profile_cosmetics#update_selection"
    post "/profile-cosmetics/admin/items" => "profile_cosmetics#create_item"
    delete "/profile-cosmetics/admin/items/:id" => "profile_cosmetics#destroy_item"
  end
end
