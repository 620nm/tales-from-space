import assert from "node:assert/strict";

const overlaps = (a, b) =>
  a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;

export function assertInventoryStorageGeometry(geometry, { root, nested, parent, controls }) {
  const rect = (id) => {
    const box = geometry.boxes[`lunatic/tfs/${id}`];
    assert.ok(box, `${id} has a rectangle`);
    return box;
  };
  const rootWindow = rect(`${root}#window`);
  const nestedWindow = rect(`${nested}#window`);
  assert.ok(rootWindow.w > 0 && rootWindow.h > 0 && nestedWindow.w > 0 && nestedWindow.h > 0,
    "both storage trays render");
  for (const [name, box] of [["root", rootWindow], ["nested", nestedWindow]])
    assert.ok(box.x >= 0 && box.y >= 0 && box.x + box.w <= geometry.viewport.w && box.y + box.h <= geometry.viewport.h,
      `${name} tray fits the viewport`);
  assert.ok(rootWindow.x > geometry.viewport.w * 0.2 && rootWindow.y > geometry.viewport.h * 0.2,
    "root tray keeps its HUD-origin placement");
  for (const id of controls)
    assert.ok(!overlaps(rootWindow, rect(id)), `root tray clears ${id}`);
  assert.ok(!overlaps(nestedWindow, rect(parent)), "nested tray fans away from its parent slot");
  assert.ok(!overlaps(nestedWindow, rootWindow), "nested tray does not inherit root placement");
}
