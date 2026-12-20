import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { htmlSafe } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DModal from "discourse/components/d-modal";

const eq = (a, b) => a === b;
const gt = (a, b) => Number(a) > Number(b);

const PAGE_SIZE = 24;

const COLOR_PRESETS = [
  { label: "Émeraude", hex: "#0a1d17" },
  { label: "Nuit bleue", hex: "#0f1526" },
  { label: "Prune", hex: "#1c1026" },
  { label: "Ambre", hex: "#1c160e" },
  { label: "Ardoise", hex: "#111214" },
];

const SLOTS_META = [
  {
    key: "card_banner",
    icon: "🖼️",
    label: "Bannière",
    modalTitle: "🖼️ Bibliothèque — Bannières",
    emptyHint: "Bannière animée CSS ou image/GIF paysage en haut de la carte",
  },
  {
    key: "avatar_frame",
    icon: "🔥",
    label: "Cadre avatar",
    modalTitle: "🔥 Bibliothèque — Cadres d'avatar",
    emptyHint: "Anneau animé CSS ou décoration transparente autour de l'avatar",
  },
  {
    key: "name_plate",
    icon: "🏷️",
    label: "Plaque pseudo",
    modalTitle: "🏷️ Bibliothèque — Plaques de pseudo",
    emptyHint: "Fond animé derrière votre pseudo sur la carte et les messages",
  },
  {
    key: "card_effect",
    icon: "✨",
    label: "Effet carte",
    modalTitle: "✨ Bibliothèque — Effets de carte",
    emptyHint: "Particules ou lueur animée sur toute la carte",
  },
];

function normalizeText(value) {
  return String(value || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .trim();
}

export default class ProfileCosmeticsPicker extends Component {
  @service currentUser;
  @service siteSettings;
  @service router;

  @tracked loading = true;
  @tracked saving = false;
  @tracked savedNotice = false;
  @tracked hasUnsavedChanges = false;
  @tracked uploadingCustom = false;
  @tracked uploadingAdmin = false;
  @tracked uploadFeedback = "";

  // État du modal bibliothèque
  @tracked modalSlot = null;
  @tracked selectedCategory = "all";
  @tracked sourceFilter = "all"; // "all" | "preset" | "uploaded"
  @tracked modalSearch = "";
  @tracked visibleLimit = PAGE_SIZE;

  @tracked items = [];
  @tracked categoriesBySlot = {};
  @tracked allowCustomUrls = true;
  @tracked isStaff = false;

  @tracked selection = {
    card_banner: "",
    avatar_frame: "",
    name_plate: "",
    card_effect: "",
    card_color: "#0a1d17",
    status_text: "",
  };
  @tracked customUrlInput = "";

  // Ajout admin dans le modal
  @tracked adminName = "";
  @tracked adminCategory = "";
  @tracked adminUrl = "";
  @tracked addingAdminItem = false;

  // Gestion des catégories (Admin)
  @tracked showCategoryManager = false;
  @tracked newCategoryName = "";
  @tracked busyCategoryAction = false;
  @tracked editingCategoryOldName = null;
  @tracked editingCategoryNewName = "";

  // Édition rapide d'un goodie importé (Admin)
  @tracked editingItemId = null;
  @tracked editItemName = "";
  @tracked editItemCategory = "";
  @tracked savingItemEdit = false;

  constructor() {
    super(...arguments);
    if (this.canRender) {
      this._loadCatalog();
    }
  }

  get targetUser() {
    return this.args.outletArgs?.model || this.args.model || null;
  }

  get isOwnPreferences() {
    if (!this.currentUser) {
      return false;
    }
    if (this.targetUser) {
      return this.targetUser.id === this.currentUser.id;
    }
    const url = (
      this.router?.currentURL ||
      window.location.pathname ||
      ""
    ).toLowerCase();
    const myUsername = (this.currentUser.username || "").toLowerCase();
    return (
      url.includes("/my/preferences") ||
      url.includes(`/u/${myUsername}/preferences`)
    );
  }

  get canRender() {
    return Boolean(
      this.siteSettings?.profile_cosmetics_enabled && this.isOwnPreferences
    );
  }

  get maxUploadKb() {
    return this.siteSettings?.profile_cosmetics_max_upload_kb || 2048;
  }

  get autoConvertGif() {
    return (
      this.siteSettings?.profile_cosmetics_auto_convert_gif_to_webp !== false
    );
  }

  get colorPresets() {
    return COLOR_PRESETS.map((preset) => ({
      ...preset,
      style: htmlSafe(`background-color: ${preset.hex};`),
    }));
  }

  get previewCardColor() {
    const color = this.selection.card_color || "";
    return /^#[0-9a-fA-F]{6}$/.test(color) ? color : "#0a1d17";
  }

  get previewStyle() {
    return htmlSafe(
      `--dpc-preview-bg: ${this.previewCardColor}; background-color: ${this.previewCardColor};`
    );
  }

  get itemsById() {
    return Object.fromEntries(this.items.map((i) => [i.id, i]));
  }

  _resolveSlot(val) {
    if (!val) {
      return { url: null, presetKey: null };
    }
    if (val.startsWith("preset:")) {
      return { url: null, presetKey: val.slice("preset:".length) };
    }
    if (val.startsWith("custom:")) {
      return { url: val.slice("custom:".length), presetKey: null };
    }
    const found = this.itemsById[val];
    if (!found) {
      return { url: null, presetKey: null };
    }
    return found.is_preset
      ? { url: null, presetKey: found.preset_key }
      : { url: found.url, presetKey: null };
  }

  get previewState() {
    return {
      cardBanner: this._resolveSlot(this.selection.card_banner),
      avatarFrame: this._resolveSlot(this.selection.avatar_frame),
      namePlate: this._resolveSlot(this.selection.name_plate),
      cardEffect: this._resolveSlot(this.selection.card_effect),
    };
  }

  get slotRows() {
    return SLOTS_META.map((meta) => {
      const val = this.selection[meta.key] || "";
      const slotCount = this.items.filter((i) => i.slot === meta.key).length;
      const resolved = this._resolveSlot(val);
      let activeName = "Aucun";

      if (val.startsWith("custom:")) {
        activeName = "Fichier / URL personnalisé";
      } else if (val && this.itemsById[val]) {
        activeName = this.itemsById[val].name;
      }

      return {
        ...meta,
        slotCount,
        hasValue: Boolean(val),
        activeName,
        activeThumb: resolved.url,
        activePresetKey: resolved.presetKey,
      };
    });
  }

  get activeSlotMeta() {
    return SLOTS_META.find((s) => s.key === this.modalSlot) || null;
  }

  get modalTitle() {
    return this.activeSlotMeta?.modalTitle || "Bibliothèque";
  }

  get modalSlotItems() {
    if (!this.modalSlot) {
      return [];
    }
    return this.items.filter((item) => item.slot === this.modalSlot);
  }

  get modalUploadedCount() {
    return this.modalSlotItems.filter((item) => !item.is_preset).length;
  }

  get modalPresetCount() {
    return this.modalSlotItems.filter((item) => item.is_preset).length;
  }

  get modalCurrentValue() {
    return this.modalSlot ? this.selection[this.modalSlot] || "" : "";
  }

  get modalSourceItems() {
    if (this.sourceFilter === "preset") {
      return this.modalSlotItems.filter((item) => item.is_preset);
    }
    if (this.sourceFilter === "uploaded") {
      return this.modalSlotItems.filter((item) => !item.is_preset);
    }
    return this.modalSlotItems;
  }

  // Toutes les catégories de la rubrique (y compris les catégories vides créées par le staff)
  get allSlotCategories() {
    if (!this.modalSlot) {
      return [];
    }
    const map = new Map();
    const saved = this.categoriesBySlot[this.modalSlot] || [];

    saved.forEach((cat) => {
      const label = String(cat || "").trim();
      const key = normalizeText(label);
      if (key && !map.has(key)) {
        map.set(key, { key, label, totalCount: 0, filteredCount: 0 });
      }
    });

    this.modalSlotItems.forEach((item) => {
      const label = (item.category || "").trim();
      const key = normalizeText(label);
      if (key) {
        if (!map.has(key)) {
          map.set(key, { key, label, totalCount: 0, filteredCount: 0 });
        }
        map.get(key).totalCount += 1;
      }
    });

    this.modalSourceItems.forEach((item) => {
      const key = normalizeText(item.category);
      if (key && map.has(key)) {
        map.get(key).filteredCount += 1;
      }
    });

    return Array.from(map.values()).sort((a, b) =>
      a.label.localeCompare(b.label, "fr", { sensitivity: "base" })
    );
  }

  // Pilules affichées en haut du modal (les catégories vides ne sont visibles que par le staff)
  get visibleFilterCategories() {
    return this.allSlotCategories.filter(
      (cat) => cat.filteredCount > 0 || this.isStaff
    );
  }

  get uncategorizedCount() {
    return this.modalSourceItems.filter((item) => !normalizeText(item.category))
      .length;
  }

  get hasModalCategories() {
    return this.visibleFilterCategories.length > 0;
  }

  get filteredModalItems() {
    const q = normalizeText(this.modalSearch);

    return this.modalSourceItems.filter((item) => {
      const catNorm = normalizeText(item.category);

      if (this.selectedCategory === "__none__") {
        if (catNorm) {
          return false;
        }
      } else if (
        this.selectedCategory !== "all" &&
        catNorm !== this.selectedCategory
      ) {
        return false;
      }

      if (q) {
        return normalizeText(item.name).includes(q) || catNorm.includes(q);
      }

      return true;
    });
  }

  get visibleModalItems() {
    return this.filteredModalItems.slice(0, this.visibleLimit);
  }

  get remainingModalCount() {
    return Math.max(0, this.filteredModalItems.length - this.visibleLimit);
  }

  get userAvatarUrl() {
    const tpl = this.currentUser?.avatar_template || "";
    return tpl.replace("{size}", "120");
  }

  get displayName() {
    return this.currentUser?.name || this.currentUser?.username || "";
  }

  async _loadCatalog({ preserveSelection = false } = {}) {
    this.loading = true;
    try {
      const data = await ajax("/profile-cosmetics/catalog.json");
      this.items = data.items || [];
      this.categoriesBySlot = data.categories || {};
      this.allowCustomUrls = Boolean(data.allow_custom_urls);
      this.isStaff = Boolean(data.is_staff);
      if (!preserveSelection) {
        this.selection = {
          card_banner: data.selection?.card_banner || "",
          avatar_frame: data.selection?.avatar_frame || "",
          name_plate: data.selection?.name_plate || "",
          card_effect: data.selection?.card_effect || "",
          card_color: data.selection?.card_color || "#0a1d17",
          status_text: data.selection?.status_text || "",
        };
        this.hasUnsavedChanges = false;
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.loading = false;
    }
  }

  async _uploadFile(file) {
    const isGif = /\.gif$/i.test(file.name) || file.type === "image/gif";
    const allowedKb =
      isGif && this.autoConvertGif
        ? Math.min(this.maxUploadKb * 4, 10240)
        : this.maxUploadKb;

    if (file.size > allowedKb * 1024) {
      window.alert(
        `Fichier trop lourd (${Math.round(file.size / 1024)} Ko). Maximum autorisé : ${allowedKb} Ko.`
      );
      return null;
    }

    this.uploadFeedback = "";

    const formData = new FormData();
    formData.append("file", file);
    if (this.modalSlot) {
      formData.append("slot", this.modalSlot);
    }

    const res = await ajax("/profile-cosmetics/upload.json", {
      type: "POST",
      data: formData,
      processData: false,
      contentType: false,
    });

    if (res?.converted) {
      this.uploadFeedback = `⚡ GIF optimisé en WebP animé : ${res.original_kb} Ko → ${res.final_kb} Ko`;
    }

    return res?.url || null;
  }

  @action
  openLibraryModal(slotKey) {
    this.modalSlot = slotKey;
    this.selectedCategory = "all";
    this.sourceFilter = "all";
    this.modalSearch = "";
    this.visibleLimit = PAGE_SIZE;
    this.adminCategory = "";
    this.editingCategoryOldName = null;
    this.editingCategoryNewName = "";
    this.newCategoryName = "";
    this.editingItemId = null;
    this.uploadFeedback = "";

    const current = this.selection[slotKey] || "";
    this.customUrlInput = current.startsWith("custom:")
      ? current.slice("custom:".length)
      : "";
  }

  @action
  closeLibraryModal() {
    this.modalSlot = null;
    this.editingCategoryOldName = null;
    this.editingItemId = null;
  }

  @action
  setSourceFilter(filter) {
    this.sourceFilter = filter;
    this.selectedCategory = "all";
    this.visibleLimit = PAGE_SIZE;
  }

  @action
  setCategoryFilter(catKey) {
    this.selectedCategory = catKey;
    this.visibleLimit = PAGE_SIZE;
  }

  @action
  updateModalSearch(event) {
    this.modalSearch = event.target.value;
    this.visibleLimit = PAGE_SIZE;
  }

  @action
  loadMoreItems() {
    this.visibleLimit += PAGE_SIZE;
  }

  @action
  clearSlot(slotKey, event) {
    event?.stopPropagation?.();
    this.selection = { ...this.selection, [slotKey]: "" };
    this.savedNotice = false;
    this.hasUnsavedChanges = true;
  }

  @action
  selectFromModal(value) {
    if (!this.modalSlot) {
      return;
    }
    this.selection = { ...this.selection, [this.modalSlot]: value };
    this.savedNotice = false;
    this.hasUnsavedChanges = true;
    this.modalSlot = null;
  }

  @action
  updateCustomUrl(event) {
    this.customUrlInput = event.target.value;
  }

  @action
  applyCustomUrl() {
    if (!this.modalSlot) {
      return;
    }
    const cleaned = this.customUrlInput.trim();
    const nextVal = cleaned ? `custom:${cleaned}` : "";
    this.selection = { ...this.selection, [this.modalSlot]: nextVal };
    this.savedNotice = false;
    this.hasUnsavedChanges = true;
    this.modalSlot = null;
  }

  @action
  async uploadCustomFile(event) {
    const file = event.target.files?.[0];
    if (!file || this.uploadingCustom || !this.modalSlot) {
      return;
    }

    this.uploadingCustom = true;
    try {
      const url = await this._uploadFile(file);
      if (url) {
        this.customUrlInput = url;
        this.selection = {
          ...this.selection,
          [this.modalSlot]: `custom:${url}`,
        };
        this.savedNotice = false;
        this.hasUnsavedChanges = true;
        this.modalSlot = null;
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.uploadingCustom = false;
      event.target.value = "";
    }
  }

  @action
  async uploadAdminFile(event) {
    const file = event.target.files?.[0];
    if (!file || this.uploadingAdmin) {
      return;
    }

    this.uploadingAdmin = true;
    try {
      const url = await this._uploadFile(file);
      if (url) {
        this.adminUrl = url;
        if (!this.adminName.trim()) {
          this.adminName = file.name
            .replace(/\.[^.]+$/, "")
            .replace(/[_-]+/g, " ")
            .trim()
            .slice(0, 60);
        }
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.uploadingAdmin = false;
      event.target.value = "";
    }
  }

  @action
  updateStatusText(event) {
    this.selection = {
      ...this.selection,
      status_text: event.target.value.slice(0, 40),
    };
    this.savedNotice = false;
    this.hasUnsavedChanges = true;
  }

  @action
  setCardColor(hex) {
    this.selection = { ...this.selection, card_color: hex };
    this.savedNotice = false;
    this.hasUnsavedChanges = true;
  }

  @action
  onColorInput(event) {
    this.setCardColor(event.target.value);
  }

  @action
  async saveSelection() {
    this.saving = true;
    this.savedNotice = false;
    try {
      await ajax("/profile-cosmetics/selection.json", {
        type: "PUT",
        data: this.selection,
      });
      this.savedNotice = true;
      this.hasUnsavedChanges = false;
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.saving = false;
    }
  }

  @action
  updateAdminField(field, event) {
    this[field] = event.target.value;
  }

  @action
  async addAdminItem(event) {
    event?.preventDefault?.();
    if (this.addingAdminItem || !this.modalSlot) {
      return;
    }
    const name = this.adminName.trim();
    const url = this.adminUrl.trim();
    if (!name || !url) {
      window.alert(
        "Indiquez un nom et importez un fichier (ou collez une URL)."
      );
      return;
    }
    this.addingAdminItem = true;
    try {
      await ajax("/profile-cosmetics/admin/items.json", {
        type: "POST",
        data: {
          slot: this.modalSlot,
          name,
          category: this.adminCategory.trim(),
          url,
        },
      });
      this.adminName = "";
      this.adminUrl = "";
      this.uploadFeedback = "";
      await this._loadCatalog({ preserveSelection: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.addingAdminItem = false;
    }
  }

  @action
  startEditItem(item, event) {
    event.stopPropagation();
    this.editingItemId = item.id;
    this.editItemName = item.name || "";
    this.editItemCategory = item.category || "";
  }

  @action
  cancelEditItem() {
    this.editingItemId = null;
    this.editItemName = "";
    this.editItemCategory = "";
  }

  @action
  async saveEditItem() {
    if (!this.editingItemId || this.savingItemEdit) {
      return;
    }
    const name = this.editItemName.trim();
    if (!name) {
      window.alert("Le nom ne peut pas être vide.");
      return;
    }

    this.savingItemEdit = true;
    try {
      await ajax(`/profile-cosmetics/admin/items/${this.editingItemId}.json`, {
        type: "PUT",
        data: {
          name,
          category: this.editItemCategory.trim(),
        },
      });
      this.cancelEditItem();
      await this._loadCatalog({ preserveSelection: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.savingItemEdit = false;
    }
  }

  @action
  async deleteAdminItem(itemId, event) {
    event.stopPropagation();
    if (!window.confirm("Supprimer ce cosmétique de la bibliothèque ?")) {
      return;
    }
    try {
      await ajax(`/profile-cosmetics/admin/items/${itemId}.json`, {
        type: "DELETE",
      });
      if (this.editingItemId === itemId) {
        this.cancelEditItem();
      }
      await this._loadCatalog({ preserveSelection: true });
    } catch (e) {
      popupAjaxError(e);
    }
  }

  // --- GESTION DES CATÉGORIES (ADMIN) ---
  @action
  toggleCategoryManager() {
    this.showCategoryManager = !this.showCategoryManager;
    this.editingCategoryOldName = null;
  }

  @action
  async createCategory() {
    if (!this.modalSlot || this.busyCategoryAction) {
      return;
    }
    const name = this.newCategoryName.trim();
    if (!name) {
      return;
    }

    this.busyCategoryAction = true;
    try {
      await ajax("/profile-cosmetics/admin/categories.json", {
        type: "POST",
        data: { slot: this.modalSlot, name },
      });
      this.newCategoryName = "";
      this.adminCategory = name;
      await this._loadCatalog({ preserveSelection: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busyCategoryAction = false;
    }
  }

  @action
  startRenameCategory(label) {
    this.editingCategoryOldName = label;
    this.editingCategoryNewName = label;
  }

  @action
  cancelRenameCategory() {
    this.editingCategoryOldName = null;
    this.editingCategoryNewName = "";
  }

  @action
  async confirmRenameCategory() {
    if (
      !this.modalSlot ||
      !this.editingCategoryOldName ||
      this.busyCategoryAction
    ) {
      return;
    }
    const oldName = this.editingCategoryOldName;
    const newName = this.editingCategoryNewName.trim();
    if (!newName) {
      window.alert("Indiquez un nouveau nom de catégorie.");
      return;
    }

    this.busyCategoryAction = true;
    try {
      await ajax("/profile-cosmetics/admin/categories.json", {
        type: "PUT",
        data: {
          slot: this.modalSlot,
          old_name: oldName,
          new_name: newName,
        },
      });
      if (this.selectedCategory === normalizeText(oldName)) {
        this.selectedCategory = normalizeText(newName);
      }
      if (normalizeText(this.adminCategory) === normalizeText(oldName)) {
        this.adminCategory = newName;
      }
      this.cancelRenameCategory();
      await this._loadCatalog({ preserveSelection: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busyCategoryAction = false;
    }
  }

  @action
  async deleteCategory(label) {
    if (!this.modalSlot || this.busyCategoryAction) {
      return;
    }
    const ok = window.confirm(
      `Supprimer la catégorie « ${label} » ? Les goodies qu'elle contient ne seront pas supprimés et passeront dans « Autres ».`
    );
    if (!ok) {
      return;
    }

    this.busyCategoryAction = true;
    try {
      const qs = `slot=${encodeURIComponent(this.modalSlot)}&name=${encodeURIComponent(label)}`;
      await ajax(`/profile-cosmetics/admin/categories.json?${qs}`, {
        type: "DELETE",
      });
      if (this.selectedCategory === normalizeText(label)) {
        this.selectedCategory = "all";
      }
      if (normalizeText(this.adminCategory) === normalizeText(label)) {
        this.adminCategory = "";
      }
      if (this.editingCategoryOldName === label) {
        this.cancelRenameCategory();
      }
      await this._loadCatalog({ preserveSelection: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busyCategoryAction = false;
    }
  }

  <template>
    {{#if this.canRender}}
      <section class="dpc-picker-box">
        <div class="dpc-picker-header">
          <div>
            <h3>✨ Personnalisation de la carte profil</h3>
            <p class="dpc-subtitle">
              Choisissez vos décorations dans chaque bibliothèque, puis enregistrez.
            </p>
          </div>

          <button
            type="button"
            class="btn btn-primary dpc-save-btn"
            disabled={{this.saving}}
            {{on "click" this.saveSelection}}
          >
            {{#if this.saving}}
              Enregistrement...
            {{else if this.hasUnsavedChanges}}
              💾 Enregistrer mes effets *
            {{else}}
              💾 Enregistrer mes effets
            {{/if}}
          </button>
        </div>

        {{#if this.savedNotice}}
          <p class="dpc-saved-notice">
            ✓ Effets enregistrés ! Rechargez le forum (Ctrl + F5) pour les voir sur votre carte.
          </p>
        {{/if}}

        {{#if this.uploadFeedback}}
          <p class="dpc-upload-feedback">{{this.uploadFeedback}}</p>
        {{/if}}

        <div class="dpc-layout">
          {{! APERÇU EN DIRECT }}
          <div class="dpc-preview-col">
            <div class="dpc-preview-card" style={{this.previewStyle}}>
              {{#if this.previewState.cardEffect.url}}
                <img
                  src={{this.previewState.cardEffect.url}}
                  alt=""
                  class="dpc-preview-effect"
                />
              {{else if this.previewState.cardEffect.presetKey}}
                <div
                  class="dpc-preview-effect-preset"
                  data-preset={{this.previewState.cardEffect.presetKey}}
                ></div>
              {{/if}}

              <div
                class="dpc-preview-banner"
                data-preset={{this.previewState.cardBanner.presetKey}}
              >
                {{#if this.previewState.cardBanner.url}}
                  <img
                    src={{this.previewState.cardBanner.url}}
                    alt=""
                    class="dpc-preview-banner-img"
                  />
                {{/if}}
              </div>

              <div class="dpc-preview-body">
                <div class="dpc-preview-top-row">
                  <div class="dpc-preview-avatar-wrap">
                    <img
                      src={{this.userAvatarUrl}}
                      alt={{this.currentUser.username}}
                      class="dpc-preview-avatar"
                    />
                    {{#if this.previewState.avatarFrame.url}}
                      <img
                        src={{this.previewState.avatarFrame.url}}
                        alt=""
                        class="dpc-preview-frame"
                      />
                    {{else if this.previewState.avatarFrame.presetKey}}
                      <span
                        class="dpc-preview-frame-preset"
                        data-preset={{this.previewState.avatarFrame.presetKey}}
                      ></span>
                    {{/if}}
                    <span class="dpc-preview-online-dot"></span>
                  </div>

                  {{#if this.selection.status_text}}
                    <div class="dpc-preview-bubble">
                      <span>{{this.selection.status_text}}</span>
                    </div>
                  {{/if}}
                </div>

                <div class="dpc-preview-name-wrap">
                  {{#if this.previewState.namePlate.url}}
                    <span class="dpc-preview-name dpc-has-plate">
                      <img
                        src={{this.previewState.namePlate.url}}
                        alt=""
                        class="dpc-preview-plate-bg"
                      />
                      <span class="dpc-preview-name-text">
                        {{this.displayName}}
                      </span>
                    </span>
                  {{else if this.previewState.namePlate.presetKey}}
                    <span
                      class="dpc-preview-name dpc-has-plate-preset"
                      data-preset={{this.previewState.namePlate.presetKey}}
                    >
                      <span class="dpc-preview-name-text">
                        {{this.displayName}}
                      </span>
                    </span>
                  {{else}}
                    <span class="dpc-preview-name">
                      {{this.displayName}}
                    </span>
                  {{/if}}
                </div>

                <div class="dpc-preview-handle-row">
                  <span class="dpc-preview-handle">@{{this.currentUser.username}}</span>
                  <span class="dpc-preview-tag">🎲 Membre</span>
                </div>
              </div>
            </div>
          </div>

          {{! CONTRÔLES COMPACTS + ACCÈS AUX BIBLIOTHÈQUES }}
          <div class="dpc-controls-col">
            <div class="dpc-field">
              <label for="dpc-status-input">💬 Bulle de statut (40 car. max)</label>
              <input
                id="dpc-status-input"
                type="text"
                maxlength="40"
                class="dpc-input"
                placeholder="Ex : Dispo pour une partie ce soir !"
                value={{this.selection.status_text}}
                {{on "input" this.updateStatusText}}
              />
            </div>

            <div class="dpc-field">
              <span>🎨 Couleur de la carte</span>
              <div class="dpc-color-row">
                <input
                  type="color"
                  class="dpc-color-picker"
                  value={{this.previewCardColor}}
                  {{on "input" this.onColorInput}}
                />
                {{#each this.colorPresets key="hex" as |preset|}}
                  <button
                    type="button"
                    class="dpc-color-swatch {{if (eq this.previewCardColor preset.hex) 'is-active'}}"
                    style={{preset.style}}
                    title={{preset.label}}
                    {{on "click" (fn this.setCardColor preset.hex)}}
                  ></button>
                {{/each}}
              </div>
            </div>

            <div class="dpc-slots-list">
              {{#each this.slotRows key="key" as |row|}}
                <div class="dpc-slot-row">
                  <button
                    type="button"
                    class="dpc-slot-row-btn"
                    {{on "click" (fn this.openLibraryModal row.key)}}
                  >
                    <span class="dpc-slot-thumb-box">
                      {{#if row.activeThumb}}
                        <img src={{row.activeThumb}} alt="" class="dpc-slot-thumb-img" />
                      {{else if row.activePresetKey}}
                        <span
                          class="dpc-preset-thumb dpc-preset-thumb--mini dpc-preset-thumb--{{row.key}}"
                          data-preset={{row.activePresetKey}}
                        ></span>
                      {{else}}
                        <span class="dpc-slot-thumb-icon">{{row.icon}}</span>
                      {{/if}}
                    </span>

                    <span class="dpc-slot-row-info">
                      <span class="dpc-slot-row-title">{{row.label}}</span>
                      <span class="dpc-slot-row-value">{{row.activeName}}</span>
                    </span>

                    <span class="dpc-slot-row-cta">
                      Choisir ({{row.slotCount}})
                    </span>
                  </button>

                  {{#if row.hasValue}}
                    <button
                      type="button"
                      class="dpc-slot-clear-btn"
                      title="Retirer"
                      {{on "click" (fn this.clearSlot row.key)}}
                    >
                      ✕
                    </button>
                  {{/if}}
                </div>
              {{/each}}
            </div>
          </div>
        </div>
      </section>

      {{! MODAL BIBLIOTHÈQUE DE GOODIES PAR CATÉGORIE }}
      {{#if this.modalSlot}}
        <DModal
          @title={{this.modalTitle}}
          @closeModal={{this.closeLibraryModal}}
          class="dpc-library-modal"
        >
          <:body>
            {{#if this.activeSlotMeta.emptyHint}}
              <p class="dpc-modal-hint">{{this.activeSlotMeta.emptyHint}}</p>
            {{/if}}

            {{! BARRE DE RECHERCHE + FILTRES SOURCE & CATÉGORIES }}
            <div class="dpc-modal-toolbar">
              <div class="dpc-modal-search-row">
                <input
                  type="search"
                  class="dpc-input dpc-modal-search"
                  placeholder="🔍 Rechercher par nom ou catégorie..."
                  value={{this.modalSearch}}
                  {{on "input" this.updateModalSearch}}
                />

                {{#if (gt this.modalUploadedCount 0)}}
                  <div class="dpc-source-pills">
                    <button
                      type="button"
                      class="dpc-source-pill {{if (eq this.sourceFilter 'all') 'is-active'}}"
                      {{on "click" (fn this.setSourceFilter "all")}}
                    >
                      Tout ({{this.modalSlotItems.length}})
                    </button>
                    <button
                      type="button"
                      class="dpc-source-pill {{if (eq this.sourceFilter 'preset') 'is-active'}}"
                      {{on "click" (fn this.setSourceFilter "preset")}}
                    >
                      ⚡ CSS ({{this.modalPresetCount}})
                    </button>
                    <button
                      type="button"
                      class="dpc-source-pill {{if (eq this.sourceFilter 'uploaded') 'is-active'}}"
                      {{on "click" (fn this.setSourceFilter "uploaded")}}
                    >
                      🖼️ Importés ({{this.modalUploadedCount}})
                    </button>
                  </div>
                {{/if}}
              </div>

              {{#if this.hasModalCategories}}
                <div class="dpc-cat-pills">
                  <button
                    type="button"
                    class="dpc-cat-pill {{if (eq this.selectedCategory 'all') 'is-active'}}"
                    {{on "click" (fn this.setCategoryFilter "all")}}
                  >
                    Toutes ({{this.modalSourceItems.length}})
                  </button>

                  {{#each this.visibleFilterCategories key="key" as |cat|}}
                    <button
                      type="button"
                      class="dpc-cat-pill {{if (eq this.selectedCategory cat.key) 'is-active'}}"
                      {{on "click" (fn this.setCategoryFilter cat.key)}}
                    >
                      {{cat.label}} ({{cat.filteredCount}})
                    </button>
                  {{/each}}

                  {{#if (gt this.uncategorizedCount 0)}}
                    <button
                      type="button"
                      class="dpc-cat-pill {{if (eq this.selectedCategory '__none__') 'is-active'}}"
                      {{on "click" (fn this.setCategoryFilter "__none__")}}
                    >
                      Autres ({{this.uncategorizedCount}})
                    </button>
                  {{/if}}
                </div>
              {{/if}}
            </div>

            {{! GRILLE DES GOODIES (PAGINÉE PAR 24) }}
            {{#if this.loading}}
              <p>Chargement de la bibliothèque...</p>
            {{else}}
              <div class="dpc-modal-grid dpc-modal-grid--{{this.modalSlot}}">
                <button
                  type="button"
                  class="dpc-item-card {{if (eq this.modalCurrentValue '') 'is-selected'}}"
                  {{on "click" (fn this.selectFromModal "")}}
                >
                  <span class="dpc-item-none">Aucun</span>
                </button>

                {{#each this.visibleModalItems key="id" as |item|}}
                  <div
                    class="dpc-item-card {{if (eq this.modalCurrentValue item.id) 'is-selected'}}"
                  >
                    <button
                      type="button"
                      class="dpc-item-select-btn"
                      {{on "click" (fn this.selectFromModal item.id)}}
                    >
                      <span class="dpc-item-thumb-wrap">
                        {{#if item.is_preset}}
                          <span
                            class="dpc-preset-thumb dpc-preset-thumb--{{item.slot}}"
                            data-preset={{item.preset_key}}
                          ></span>
                        {{else}}
                          <img
                            src={{item.url}}
                            alt={{item.name}}
                            class="dpc-item-thumb"
                            loading="lazy"
                          />
                        {{/if}}
                      </span>
                      <span class="dpc-item-name">{{item.name}}</span>
                      {{#if item.category}}
                        <span class="dpc-item-cat-tag">
                          {{#if item.is_preset}}⚡ {{/if}}{{item.category}}
                        </span>
                      {{/if}}
                    </button>

                    {{#if this.isStaff}}
                      {{#unless item.is_preset}}
                        <button
                          type="button"
                          class="dpc-item-edit"
                          title="Renommer ou changer de catégorie"
                          {{on "click" (fn this.startEditItem item)}}
                        >
                          ✎
                        </button>
                        <button
                          type="button"
                          class="dpc-item-delete"
                          title="Supprimer de la bibliothèque"
                          {{on "click" (fn this.deleteAdminItem item.id)}}
                        >
                          ✕
                        </button>
                      {{/unless}}
                    {{/if}}
                  </div>
                {{/each}}
              </div>

              {{#if (gt this.remainingModalCount 0)}}
                <div class="dpc-load-more-wrap">
                  <button
                    type="button"
                    class="btn btn-default"
                    {{on "click" this.loadMoreItems}}
                  >
                    Afficher plus ({{this.remainingModalCount}} restants)
                  </button>
                </div>
              {{/if}}

              {{#if (eq this.filteredModalItems.length 0)}}
                <p class="dpc-modal-empty">
                  Aucun cosmétique dans cette catégorie.
                </p>
              {{/if}}
            {{/if}}

            {{! ÉDITION RAPIDE D'UN GOODIE IMPORTÉ (ADMIN) }}
            {{#if this.editingItemId}}
              <div class="dpc-modal-section dpc-edit-item-box">
                <h4>✏️ Modifier ce cosmétique</h4>
                <div class="dpc-admin-fields">
                  <input
                    type="text"
                    class="dpc-input"
                    placeholder="Nom du cosmétique"
                    value={{this.editItemName}}
                    {{on "input" (fn this.updateAdminField "editItemName")}}
                  />
                  <select
                    class="dpc-input"
                    value={{this.editItemCategory}}
                    {{on "change" (fn this.updateAdminField "editItemCategory")}}
                  >
                    <option value="" selected={{eq this.editItemCategory ""}}>
                      — Sans catégorie (Autres) —
                    </option>
                    {{#each this.allSlotCategories key="key" as |cat|}}
                      <option
                        value={{cat.label}}
                        selected={{eq this.editItemCategory cat.label}}
                      >
                        {{cat.label}}
                      </option>
                    {{/each}}
                  </select>
                  <button
                    type="button"
                    class="btn btn-primary"
                    disabled={{this.savingItemEdit}}
                    {{on "click" this.saveEditItem}}
                  >
                    💾 Enregistrer
                  </button>
                  <button
                    type="button"
                    class="btn btn-default"
                    {{on "click" this.cancelEditItem}}
                  >
                    Annuler
                  </button>
                </div>
              </div>
            {{/if}}

            {{! IMPORT PERSONNEL OU URL LIBRE }}
            {{#if this.allowCustomUrls}}
              <div class="dpc-modal-section">
                <h4>📁 Utiliser votre propre image / GIF</h4>
                <div class="dpc-custom-url-row">
                  <label class="btn btn-default dpc-upload-btn {{if this.uploadingCustom 'is-disabled'}}">
                    <span>
                      {{if this.uploadingCustom "⏳ Envoi..." "📁 Importer un fichier"}}
                    </span>
                    <input
                      type="file"
                      class="dpc-hidden-file-input"
                      accept=".gif,.webp,.png,.jpg,.jpeg,image/gif,image/webp,image/png,image/jpeg"
                      disabled={{this.uploadingCustom}}
                      {{on "change" this.uploadCustomFile}}
                    />
                  </label>

                  <input
                    type="text"
                    class="dpc-input"
                    placeholder="Ou collez une URL (/uploads/... ou https://...)"
                    value={{this.customUrlInput}}
                    {{on "input" this.updateCustomUrl}}
                  />
                  <button
                    type="button"
                    class="btn btn-primary"
                    {{on "click" this.applyCustomUrl}}
                  >
                    Appliquer
                  </button>
                </div>
                <p class="dpc-upload-hint">
                  GIF (converti automatiquement en WebP animé), WebP, PNG ou JPG (max {{this.maxUploadKb}} Ko).
                </p>
              </div>
            {{/if}}

            {{! ZONE ADMIN : GESTION DES CATÉGORIES + AJOUT DE GOODIE }}
            {{#if this.isStaff}}
              <div class="dpc-modal-section dpc-admin-section">
                <div class="dpc-admin-header-row">
                  <h4>🛠️ Admin : bibliothèque « {{this.activeSlotMeta.label}} »</h4>
                  <button
                    type="button"
                    class="btn btn-default btn-small"
                    {{on "click" this.toggleCategoryManager}}
                  >
                    🗂️ Gérer les catégories ({{this.allSlotCategories.length}})
                  </button>
                </div>

                {{#if this.showCategoryManager}}
                  <div class="dpc-cat-manager">
                    <div class="dpc-cat-create-row">
                      <input
                        type="text"
                        maxlength="40"
                        class="dpc-input"
                        placeholder="Nouvelle catégorie (ex : Pirate, Anime, Médiéval...)"
                        value={{this.newCategoryName}}
                        {{on "input" (fn this.updateAdminField "newCategoryName")}}
                      />
                      <button
                        type="button"
                        class="btn btn-primary"
                        disabled={{this.busyCategoryAction}}
                        {{on "click" this.createCategory}}
                      >
                        + Créer catégorie
                      </button>
                    </div>

                    {{#if (gt this.allSlotCategories.length 0)}}
                      <ul class="dpc-cat-manager-list">
                        {{#each this.allSlotCategories key="key" as |cat|}}
                          <li class="dpc-cat-manager-row">
                            {{#if (eq this.editingCategoryOldName cat.label)}}
                              <input
                                type="text"
                                maxlength="40"
                                class="dpc-input dpc-cat-rename-input"
                                value={{this.editingCategoryNewName}}
                                {{on "input" (fn this.updateAdminField "editingCategoryNewName")}}
                              />
                              <button
                                type="button"
                                class="btn btn-primary btn-small"
                                disabled={{this.busyCategoryAction}}
                                {{on "click" this.confirmRenameCategory}}
                              >
                                ✓
                              </button>
                              <button
                                type="button"
                                class="btn btn-default btn-small"
                                {{on "click" this.cancelRenameCategory}}
                              >
                                ✕
                              </button>
                            {{else}}
                              <span class="dpc-cat-manager-name">
                                <strong>{{cat.label}}</strong>
                                <span class="dpc-cat-manager-count">
                                  ({{cat.totalCount}})
                                </span>
                              </span>
                              <div class="dpc-cat-manager-actions">
                                <button
                                  type="button"
                                  class="btn btn-default btn-small"
                                  disabled={{this.busyCategoryAction}}
                                  {{on "click" (fn this.startRenameCategory cat.label)}}
                                >
                                  ✏️ Renommer
                                </button>
                                <button
                                  type="button"
                                  class="btn btn-danger btn-small"
                                  title="Supprimer la catégorie"
                                  disabled={{this.busyCategoryAction}}
                                  {{on "click" (fn this.deleteCategory cat.label)}}
                                >
                                  ✕
                                </button>
                              </div>
                            {{/if}}
                          </li>
                        {{/each}}
                      </ul>
                    {{else}}
                      <p class="dpc-upload-hint">
                        Aucune catégorie créée pour cette rubrique.
                      </p>
                    {{/if}}
                  </div>
                {{/if}}

                {{#if this.uploadFeedback}}
                  <p class="dpc-upload-feedback">{{this.uploadFeedback}}</p>
                {{/if}}

                <div class="dpc-admin-fields">
                  <input
                    type="text"
                    class="dpc-input"
                    placeholder="Nom du cosmétique (ex : Anneau pirate)"
                    value={{this.adminName}}
                    {{on "input" (fn this.updateAdminField "adminName")}}
                  />
                  <select
                    class="dpc-input"
                    value={{this.adminCategory}}
                    {{on "change" (fn this.updateAdminField "adminCategory")}}
                  >
                    <option value="" selected={{eq this.adminCategory ""}}>
                      — Catégorie (optionnel) —
                    </option>
                    {{#each this.allSlotCategories key="key" as |cat|}}
                      <option
                        value={{cat.label}}
                        selected={{eq this.adminCategory cat.label}}
                      >
                        {{cat.label}}
                      </option>
                    {{/each}}
                  </select>
                </div>

                <div class="dpc-admin-fields">
                  <label class="btn btn-default dpc-upload-btn {{if this.uploadingAdmin 'is-disabled'}}">
                    <span>
                      {{if this.uploadingAdmin "⏳ Envoi..." "📁 Importer"}}
                    </span>
                    <input
                      type="file"
                      class="dpc-hidden-file-input"
                      accept=".gif,.webp,.png,.jpg,.jpeg,image/gif,image/webp,image/png,image/jpeg"
                      disabled={{this.uploadingAdmin}}
                      {{on "change" this.uploadAdminFile}}
                    />
                  </label>

                  <input
                    type="text"
                    class="dpc-input"
                    placeholder="URL (/uploads/...)"
                    value={{this.adminUrl}}
                    {{on "input" (fn this.updateAdminField "adminUrl")}}
                  />

                  <button
                    type="button"
                    class="btn btn-primary"
                    disabled={{this.addingAdminItem}}
                    {{on "click" this.addAdminItem}}
                  >
                    + Ajouter
                  </button>
                </div>
              </div>
            {{/if}}
          </:body>
        </DModal>
      {{/if}}
    {{/if}}
  </template>
}
