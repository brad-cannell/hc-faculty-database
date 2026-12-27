// R determines which people match. Keep navigation local so toggling views
// never filters a second time or replaces the table the user was reading.
(() => {
  "use strict";
  const byId = id => document.getElementById(id);
  const list = byId("matches");
  const tablePanel = byId("table_view");
  const picker = byId("picker");
  let people = [];
  let selected = null;
  let tableMode = false;
  let tableOrder = null;
  let scroll = [0, 0];

  // Insert roster text as text nodes, including names with apostrophes or
  // angle brackets. Only a session-local row number is used for navigation.
  function textNode(tag, text) {
    const node = document.createElement(tag);
    node.textContent = text;
    return node;
  }

  function markRow() {
    tablePanel.querySelectorAll(".open-profile").forEach(button => {
      const active = button.dataset.key === selected;
      button.closest("tr").classList.toggle("current", active);
      button.setAttribute("aria-current", String(active));
    });
  }

  // DT replaces the widget after filtering. Restore its sort, but leave
  // paging at the first page of new matches. Never persist roster state.
  window.bindFinderTable = table => {
    if (tableOrder) table.order(tableOrder).draw();
    table.on("order.dt", () => {
      tableOrder = table.order().map(([column, direction]) => [column, direction]);
    });
    table.on("draw.dt", markRow);
    markRow();
  };

  // Reveal an off-screen selection inside its own pane without scrolling
  // the whole Web Viewer away from the search controls.
  function revealSelected() {
    const item = list.querySelector('[aria-selected="true"]');
    if (!item || !list.clientHeight) return;
    const top = item.offsetTop;
    if (top < list.scrollTop) list.scrollTop = top;
    else if (top + item.offsetHeight > list.scrollTop + list.clientHeight) {
      list.scrollTop = top + item.offsetHeight - list.clientHeight;
    }
  }

  function showMode(useTable) {
    if (tableMode && !useTable) scroll = [tablePanel.scrollLeft, tablePanel.scrollTop];
    tableMode = useTable;
    byId("profiles_mode").setAttribute("aria-pressed", String(!useTable));
    byId("table_mode").setAttribute("aria-pressed", String(useTable));
    byId("empty").hidden = people.length > 0;
    byId("profiles").hidden = useTable || !people.length;
    tablePanel.hidden = !useTable || !people.length;
    if (useTable) {
      tablePanel.scrollTo(...scroll);
      markRow();
    } else {
      revealSelected();
    }
  }

  function choose(person) {
    const key = person ? String(person.key) : null;
    if (selected !== key) byId("details").open = false;
    selected = key;
    if (!person) {
      for (const id of ["person", "initials", "appointments", "graduate", "centers"]) {
        byId(id).replaceChildren();
      }
      return;
    }

    for (const item of list.children) {
      const active = item.dataset.key === key;
      item.setAttribute("aria-selected", String(active));
      item.tabIndex = active ? 0 : -1;
    }
    picker.selectize.setValue(key, true);
    byId("person").textContent = person.first_name + " " + person.last_name;
    byId("initials").textContent = (person.first_name[0] + person.last_name[0]).toUpperCase();
    // Unit and Track are aligned by the same R summary that supplies DT.
    const tracks = person.tracks.split("\n");
    byId("appointments").replaceChildren(...person.units.split("\n").map((unit, i) => {
      const row = textNode("p", unit);
      row.append(textNode("span", " · " + tracks[i]));
      return row;
    }));
    byId("graduate").textContent = person.graduate_status;
    byId("centers").textContent = person.centers;
    markRow();
    revealSelected();
  }

  function selectKey(key) {
    const person = people.find(p => String(p.key) === key);
    if (person) choose(person);
  }

  // Keep one tab stop in the list. Arrow keys move selection and focus
  // together, so a long roster does not require tabbing through every name.
  list.addEventListener("click", event => {
    const item = event.target.closest("[data-key]");
    if (item) selectKey(item.dataset.key);
  });
  list.addEventListener("keydown", event => {
    const index = people.findIndex(p => String(p.key) === selected);
    const next = {ArrowDown: index + 1, ArrowUp: index - 1, Home: 0, End: people.length - 1};
    if (!Object.hasOwn(next, event.key)) return;
    event.preventDefault();
    const i = Math.min(people.length - 1, Math.max(0, next[event.key]));
    choose(people[i]);
    list.children[i].focus({preventScroll: true});
  });
  new ResizeObserver(revealSelected).observe(list);
  $(picker).on("change", () => selectKey(picker.value));
  byId("profiles_mode").onclick = () => showMode(false);
  byId("table_mode").onclick = () => showMode(true);
  tablePanel.addEventListener("click", event => {
    const button = event.target.closest(".open-profile");
    if (!button) return;
    selectKey(button.dataset.key);
    showMode(false);
    byId("person").focus({preventScroll: true});
  });

  window.showFinderMatches = rows => {
    people = rows;
    byId("finder").hidden = false;
    byId("result_count").textContent = "Showing " + rows.length + " current faculty";
    scroll = [0, 0];
    tablePanel.scrollTo(0, 0);
    const menu = picker.selectize;
    // A single-value Selectize blocks typing while it holds a selection.
    // Temporarily clear only the field, keeping the profile until a new
    // match is chosen. Restore it when the user leaves without choosing.
    if (!menu.finderReady) {
      menu.on("focus", () => menu.clear(true));
      menu.on("blur", () => {
        if (selected && !menu.getValue()) menu.setValue(selected, true);
      });
      menu.finderReady = true;
    }
    menu.clear(true);
    menu.clearOptions(true);
    const items = rows.map(p => {
      const name = p.first_name + " " + p.last_name;
      const units = [...new Set(p.units.split("\n"))].join(", ");
      menu.addOption({value: String(p.key), label: name + " · " + units});
      const item = document.createElement("button");
      item.type = "button";
      item.setAttribute("role", "option");
      item.dataset.key = p.key;
      item.append(textNode("strong", name), textNode("span", units));
      return item;
    });
    list.replaceChildren(...items);
    choose(rows.find(p => String(p.key) === selected) || rows[0]);
    showMode(tableMode);
  };

  // Active labels operate on the original controls so clearing one value
  // never reconstructs or resets an unrelated filter.
  byId("more").onclick = () => {
    const extra = byId("extra");
    extra.hidden = !extra.hidden;
    byId("more").setAttribute("aria-expanded", String(!extra.hidden));
  };
  const chips = byId("chips");
  function refreshChips() {
    chips.replaceChildren();
    function chip(label, remove) {
      const button = textNode("button", label);
      button.type = "button";
      button.setAttribute("aria-label", "Remove " + label);
      button.onclick = () => {
        const i = Array.from(chips.children).indexOf(button);
        remove();
        (chips.children[i] || chips.lastElementChild || byId("more")).focus();
      };
      chips.append(button);
    }
    const name = byId("name_query");
    if (name.value.trim()) chip("Name · " + name.value.trim(), () => $(name).val("").trigger("input"));
    for (const id of ["unit_filter", "track_filter", "center_filter"]) {
      const control = byId(id).selectize;
      if (!control) continue;
      for (const value of control.items) {
        chip(control.options[value].label, () => control.removeItem(value));
      }
    }
    const grad = byId("graduate_filter");
    if (grad.value !== "All") chip("Graduate faculty · " + grad.value, () => $(grad).val("All").trigger("change"));
  }
  $("#name_query").on("input change", refreshChips);
  $("#unit_filter, #track_filter, #graduate_filter, #center_filter").on("change", refreshChips);
  byId("clear_filters_empty").addEventListener("click", () => byId("name_query").focus());
})();
