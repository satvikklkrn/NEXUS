---
name: "Vyapora — Design System"
description: "Clean, high-trust Indian small-business fintech design system for kirana shopkeepers, farmers, and merchants."
---

## Overview

Vyapora ("Sync it, Trust it....") is a calm, dependable financial ledger and billing companion built for Indian kirana shopkeepers, farmers, and small merchants. The aesthetic is **Modern Minimalist Fintech**: crisp white cards resting on a soft neutral grey canvas (`#F8FAFC`), anchored by deep navy (`#0F172A`), calm teal (`#0D9488`) for settled/positive states, and warm amber (`#D97706`) for pending credit and dues.

Every surface avoids gradients, decorative noise, and gaming clutter. Generous touch targets, clear icon-plus-label pairing, and `en_IN` rupee formatting (`₹12,450.00`) make the interface effortless for first-time smartphone users in Simple Mode while scaling cleanly to power users in Advanced Mode.

## Colors

The light theme is the default polarity, with full dark mode support for low-light shop counters.

- **Deep Navy (`#0F172A`)**: Primary brand anchor for headings, key actions, and high-trust navigation.
- **Calm Teal (`#0D9488` / `#0F766E` for accessible text)**: Positive cashflow, settled bills, synced status, and primary financial actions.
- **Warm Amber (`#D97706` / `#B45309` for accessible text)**: Pending credit ("You Will Get"), overdue reminders, and low-stock alerts.
- **Crisp White (`#FFFFFF`) on Soft Slate (`#F8FAFC`)**: Card surfaces separated by subtle `#E2E8F0` borders and soft ambient shadows.

```yaml
colors:
  teal-accent: "#0D9488"
  amber-due: "#D97706"
  navy-brand: "#0F172A"
  slate-border: "#E2E8F0"
  light:
    primary: "#0F172A"
    on-primary: "#FFFFFF"
    primary-container: "#E2E8F0"
    on-primary-container: "#0F172A"
    secondary: "#0F766E"
    on-secondary: "#FFFFFF"
    secondary-container: "#CCFBF1"
    on-secondary-container: "#115E59"
    tertiary: "#B45309"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#FEF3C7"
    on-tertiary-container: "#92400E"
    error: "#B91C1C"
    on-error: "#FFFFFF"
    error-container: "#FEE2E2"
    on-error-container: "#991B1B"
    background: "#F8FAFC"
    on-background: "#0F172A"
    surface: "#F8FAFC"
    surface-container-lowest: "#FFFFFF"
    surface-container-low: "#F1F5F9"
    surface-container: "#E2E8F0"
    surface-container-high: "#CBD5E1"
    on-surface: "#0F172A"
    on-surface-variant: "#475569"
    outline: "#64748B"
    outline-variant: "#E2E8F0"
  dark:
    primary: "#F8FAFC"
    on-primary: "#0F172A"
    primary-container: "#1E293B"
    on-primary-container: "#F1F5F9"
    secondary: "#2DD4BF"
    on-secondary: "#042F2E"
    secondary-container: "#134E4A"
    on-secondary-container: "#CCFBF1"
    tertiary: "#FBBF24"
    on-tertiary: "#451A03"
    tertiary-container: "#78350F"
    on-tertiary-container: "#FEF3C7"
    error: "#FCA5A5"
    on-error: "#7F1D1D"
    error-container: "#991B1B"
    on-error-container: "#FEE2E2"
    background: "#0B1120"
    on-background: "#F1F5F9"
    surface: "#0B1120"
    surface-container-lowest: "#111827"
    surface-container-low: "#1E293B"
    surface-container: "#334155"
    surface-container-high: "#475569"
    on-surface: "#F8FAFC"
    on-surface-variant: "#CBD5E1"
    outline: "#94A3B8"
    outline-variant: "#334155"
```

## Typography

**Archivo** provides crisp, authoritative geometric headings and large rupee totals, **Commissioner** delivers high-legibility humanist body copy and labels across small Android screens, and **Source Code Pro** handles reference codes and tabular figures where needed. Currency figures always use `tabular-nums` with `en_IN` grouping (`₹12,450.00`).

```yaml
typography:
  display-lg:
    fontFamily: "Archivo"
    fontSize: 36px
    fontWeight: 700
    lineHeight: 42px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Archivo"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 34px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Archivo"
    fontSize: 24px
    fontWeight: 700
    lineHeight: 30px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Archivo"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 26px
    letterSpacing: 0px
  title-md:
    fontFamily: "Commissioner"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Commissioner"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Commissioner"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Commissioner"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0px
  label-sm:
    fontFamily: "Commissioner"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0.2px
  mono-sm:
    fontFamily: "Source Code Pro"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0px
```

## Layout & Spacing

Mobile-first fluid layout (`390px` base) with zero horizontal overflow, generous `48px+` touch targets, and a strict `4px` / `8px` spacing grid. Desktop web scales to a collapsible left sidebar (`240px`) and a `1280px` fluid workspace.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 24px
  section: 24px
  page-margin: 16px
```

## Elevation & Depth

Cards sit on `#F8FAFC` using `#FFFFFF` (`surface-container-lowest`), a crisp `1px` border (`outline-variant`), and a whisper-soft ambient shadow (`0 1px 3px rgba(15, 23, 42, 0.06)`). No heavy drop shadows, no backdrop blurs, and no gradients.

## Shapes

Friendly, approachable `14px` rounded corners on cards and action tiles, `10px` on inputs and buttons, and full pills for status badges and top sub-navigation chips.

```yaml
rounded:
  sm: 8px
  DEFAULT: 10px
  md: 12px
  lg: 14px
  xl: 20px
  full: 9999px
```

## Motion & Micro-interaction

Fast, understated feedback (`120ms` ease-out) on button taps and tab switches so the app feels snappy even on entry-level Android phones. No decorative loops or layout-shifting animations.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 200ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 150ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

- **Tone**: Warm, plain-spoken, trustworthy. Use everyday shopkeeper terms ("You Will Get", "Today's Sales", "Collect Money", "My Stock") rather than accounting jargon.
- **Capitalisation**: Title Case for navigation tabs and primary action tiles; Sentence case for helper copy and alerts.
- **Numbers**: Always format currency as `₹` with Indian numbering (`en_IN`, e.g., `₹12,450.00`) and `tabular-nums`.
- **Negative constraints**: Never use gradients, gaming badges, or unrequested promotional clutter.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Tabs** → `@components/tabs.html` — `tabs-horizontal`, `tabs-with-icon`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
