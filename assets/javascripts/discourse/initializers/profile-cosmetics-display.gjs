import { apiInitializer } from "discourse/lib/api";

function extractPresetKey(val) {
  const str = String(val || "").trim();
  if (!str.startsWith("preset:")) {
    return null;
  }
  const key = str.slice("preset:".length);
  return /^[a-z0-9-]+$/.test(key) ? key : null;
}

function isSafeCssUrl(url) {
  const str = String(url || "").trim();
  if (!/^(https?:\/\/|\/uploads\/)/i.test(str)) {
    return false;
  }
  return !/["'()\s\\]/.test(str);
}

function applyPostSlot(el, rawValue, { cssVar, urlClass, presetAttr }) {
  const presetKey = extractPresetKey(rawValue);
  if (presetKey) {
    el.setAttribute(presetAttr, presetKey);
    el.style.removeProperty(cssVar);
    el.classList.remove(urlClass);
  } else if (rawValue && isSafeCssUrl(rawValue)) {
    el.removeAttribute(presetAttr);
    el.style.setProperty(cssVar, `url("${rawValue}")`);
    el.classList.add(urlClass);
  } else {
    el.removeAttribute(presetAttr);
    el.style.removeProperty(cssVar);
    el.classList.remove(urlClass);
  }
}

function applyCosmeticsToPost(el, cosmetics) {
  if (!el) {
    return;
  }

  applyPostSlot(el, cosmetics?.avatar_frame, {
    cssVar: "--dpc-avatar-frame",
    urlClass: "dpc-has-frame",
    presetAttr: "data-dpc-frame-preset",
  });

  applyPostSlot(el, cosmetics?.name_plate, {
    cssVar: "--dpc-name-plate",
    urlClass: "dpc-has-plate",
    presetAttr: "data-dpc-plate-preset",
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
        applyCosmeticsToPost(article, cosmetics);
      }
    },
    { id: "discourse-profile-cosmetics-post" }
  );
});
