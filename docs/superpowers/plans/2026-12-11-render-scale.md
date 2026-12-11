# Render Scale Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Promote the measured 0.75 render scale into the Intel macOS player with explicit
command-line, settings-file, Moono Tweaks and launcher configuration.

**Architecture:** Parse `--render-scale`, carry it through `WindowSettings`, and let `GlfwPlatform` expose scaled `FramebufferWidth/Height` while `WindowFramebufferWidth/Height` remain native.

**Tech Stack:** C#, .NET 10, xUnit, Metal/GLFW.

**Spec:** `docs/superpowers/specs/2026-12-11-render-scale-design.md`

## Global Constraints

- Default `0.75` only on Intel macOS.
- Keep `1.0` as the default elsewhere.
- Never shrink the drawable/window size through this option.

## Review Focus

- A missing or malformed value must not change the default.
- A minimized or one-pixel window must never produce a zero render size.
- UI pointer coordinates must remain mapped through the existing rendering-size conversion.
- Intel macOS default must not affect Apple Silicon.
- Sandbox remote presentation is unchanged.

---

### Task 1: Option and Settings Plumbing

**Files:**
- Modify: `src/OniMoono.Host/Options.cs`
- Modify: `src/OniMoono.Desktop/GlfwPlatform.cs`
- Modify: `src/OniMoono.Host/Player.cs`
- Test: `tests/OniMoono.UnityEngine.Tests/RetinaSizeTests.cs`

**Interfaces:**
- Produces: `GlfwPlatform.ParseRenderScale(string) -> float`
- Produces: `GlfwPlatform.ScaleRenderSize(int2, float) -> int2`
- Produces: `Options.RenderScale` and `WindowSettings.RenderScale`.

- [x] **Step 1: Add failing tests for scale math and invalid options.**
- [x] **Step 2: Run the focused test and verify the new assertions fail.**
- [x] **Step 3: Implement parsing and propagation; Intel x64 defaults to 0.75.**
- [x] **Step 4: Run focused tests and the real Intel build.**
- [x] **Step 5: Compare `1.0`, `0.75` and `0.5` with the same save and record the result.**

### Task 2: Moono Tweaks and Settings

**Files:**
- Modify: `src/OniMoono.Host/PlayerSettings.cs`
- Modify: `src/OniMoono.Host/GameTweaks/GameTweakNames.cs`
- Modify: `src/OniMoono.Host/TweakRowState.cs`
- Modify: `src/OniMoono.Host/SettingsEdit.cs`
- Modify: `src/OniMoono.Host/Program.cs`
- Modify: `src/OniMoono.Host/Launcher/LauncherModel.cs`
- Test: `tests/OniMoono.UnityEngine.Tests/RenderScaleTests.cs`

- [x] **Step 1: Add failing tests for settings, the catalog row and saving.**
- [x] **Step 2: Verify the tests fail for the missing configuration.**
- [x] **Step 3: Add the settings field, effective-value priority and Graphics row.**
- [x] **Step 4: Add all complete-language translations and regenerate the template.**
- [x] **Step 5: Run focused tests, then build and verify the Intel player.**
