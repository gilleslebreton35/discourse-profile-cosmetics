import { apiInitializer } from "discourse/lib/api";

function applyCosmeticsToElement(el, cosmetics) {
  if (!el) {
    return;
  }

  const map = {
    avatar_frame: ["--dpc-avatar-frame", "dpc-has-frame"],
    name_plate: ["--dpc-name-plate", "dpc-has-plate"],
    card_effect: ["--dpc-card-effect", "dpc-has-effect"],
  };

  Object.entries(map).forEach(([key, [cssVar, className]]) => {
    const url = cosmetics?.[key];
    if (url) {
      el.style.setProperty(cssVar, `url("${url}")`);
      el.classList.add(className);
    } else {
      el.style.removeProperty(cssVar);
      el.classList.remove(className);
    }
  });
}

export default apiInitializer("1.14.0", (api) => {
  const siteSettings = api.container.lookup("service:site-settings");
  if (!siteSettings?.profile_cosmetics_enabled) {
    return;
  }

  // 1. Affichage dans les messages du forum
  if (siteSettings.profile_cosmetics_show_in_posts) {
    api.decorateCookedElement(
      (elem, helper) => {
        const post = helper?.getModel?.();
        const cosmetics = post?.user_profile_cosmetics;
        const article = elem.closest("article.boxed, .topic-post");
        if (article) {
          applyCosmeticsToElement(article, cosmetics);
        }
      },
      { id: "discourse-profile-cosmetics-post" }
    );
  }

  // 2. Affichage sur la carte profil (#user-card)
  const userCardController = api.container.lookup("controller:user-card");
  if (userCardController) {
    const observer = new MutationObserver(() => {
      const card = document.getElementById("user-card");
      if (!card || !card.classList.contains("show")) {
        return;
      }
      const cosmetics = userCardController.model?.profile_cosmetics || null;
      applyCosmeticsToElement(card, cosmetics);
    });

    observer.observe(document.body, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ["class"],
    });
  }
});
