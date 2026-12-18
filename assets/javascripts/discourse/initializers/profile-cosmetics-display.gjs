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
  if (
    !siteSettings?.profile_cosmetics_enabled ||
    !siteSettings?.profile_cosmetics_show_in_posts
  ) {
    return;
  }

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
});
