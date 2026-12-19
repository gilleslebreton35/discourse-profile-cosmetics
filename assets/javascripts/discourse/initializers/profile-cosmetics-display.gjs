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

  el.classList.add("dpc-post-target");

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

function findPostContainer(elem, post) {
  const direct = elem.closest(".topic-post, article[data-post-id], article.boxed");
  if (direct) {
    return direct;
  }
  if (post?.id) {
    const article = document.querySelector(`article[data-post-id="${post.id}"]`);
    return article?.closest(".topic-post") || article || null;
  }
  return null;
}

export default apiInitializer("1.14.0", (api) => {
  const siteSettings = api.container.lookup("service:site-settings");
  if (
    !siteSettings?.profile_cosmetics_enabled ||
    !siteSettings?.profile_cosmetics_show_in_posts
  ) {
    return;
  }

  if (typeof api.addTrackedPostProperties === "function") {
    api.addTrackedPostProperties("user_profile_cosmetics");
  }

  api.decorateCookedElement(
    (elem, helper) => {
      const post = helper?.getModel?.();
      if (!post) {
        return;
      }

      const cosmetics = post.user_profile_cosmetics;
      const apply = () => {
        const container = findPostContainer(elem, post);
        if (container) {
          applyCosmeticsToPost(container, cosmetics);
        }
      };

      apply();
      if (!elem.isConnected) {
        requestAnimationFrame(apply);
      }
    },
    { id: "discourse-profile-cosmetics-post" }
  );
});
