// Scope identifiers and action wrappers for rendering the gameplay HUD
// either at the top level or embedded inside an interactive camera viewport.
import type { Action } from "@lunatic/ui";
import { remoteAction } from "@lunatic/ui";
import type { Command, Handler } from "./view";

export interface HudScope {
  readonly scopeKey: string;
  readonly prefix: string;
  readonly inViewport: boolean;
  readonly camera?: string;
  wrap(action: Command): Command;
}

const CAMERA_KEY = /^[a-zA-Z0-9_:/.-]{1,64}$/;

export function isValidCameraKey(value: unknown): value is string {
  return typeof value === "string" && CAMERA_KEY.test(value) && !value.includes("..");
}

export const MAIN_HUD_SCOPE: HudScope = {
  scopeKey: "main",
  prefix: "",
  inViewport: false,
  wrap: (action) => action,
};

export function remoteHudScope(camera: string): HudScope {
  return {
    scopeKey: `remote:${camera}`,
    prefix: `remote/${camera}/`,
    inViewport: true,
    camera,
    wrap: (action) => remoteAction(camera, action as unknown as Action) as unknown as Command,
  };
}

export function id(scope: HudScope, name: string): string {
  return scope.prefix ? `${scope.prefix}${name}` : name;
}

export function act(scope: HudScope, action: Handler): Handler {
  if (!scope.inViewport) return action;
  if (typeof action === "function") {
    return (event, rawView) => {
      const result = action(event, rawView);
      return result ? scope.wrap(result) : undefined;
    };
  }
  return scope.wrap(action);
}
