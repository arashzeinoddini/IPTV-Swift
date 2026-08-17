# Skill: triaging an odd-looking React behavior

Before porting anything that looks wrong, missing, or oddly restricted, decide which of **three**
categories it falls into. The wrong call is expensive in both directions: copying a hardware workaround
makes the tvOS app feel broken, and "fixing" deliberate design silently changes the product.

| Category | Signal | What to do |
|---|---|---|
| **Bug** | the code contradicts itself, a branch is unreachable, a value is never read, a key never matches | port the behavior faithfully **and** log it in [`../KNOWN_ISSUES.md`](../KNOWN_ISSUES.md) with `file:line` |
| **Deliberate design** | the restriction has a UX reason, even an unstated one — especially anything gated on *focus* or on user attention | port it exactly; write the reason into the spec so nobody "improves" it later |
| **webOS workaround** | the thing suppressed is animation, blur, or compositing work, and suppressing it buys frame rate on weak TV hardware | restore the intent on tvOS; record it as a declared deviation in the spec's §6 |

**When it is not obvious, ask the owner** (owner instruction, 2026-08-04). Ask in chat, in Persian, as
plain numbered options — not via the question picker. One question, with your own guess and its reason
stated, is cheap; a wrong classification costs a rebuild.

## Calibration examples

- **`Marquee` scrolls only while focused** → *design*. Everything scrolling at once looks cluttered;
  focus means the user's attention is on that item, which is when revealing a clipped title is useful.
  (The planner first mis-filed this as a perf workaround — hence this skill.)
- **Modals appear with no enter/exit animation** → *webOS workaround*. Confirmed by the owner; Apple TV
  gets a subtle animation instead.
- **`no-animate` on poster-card and hero shimmers** → *webOS workaround*. Ten animated gradients per row
  cost frames on a TV; Apple TV animates them.
- **Focused buttons never actually scale** (`scale-smooth` depends on CSS vars nothing sets) → *bug*.
  Ported as-is; logged in [`../REACT_DESIGN_DEBT.md`](../REACT_DESIGN_DEBT.md) §4.
- **A mutation writes a cache key with a numeric id while the query uses a string id** → *bug*
  (KI-7); the Swift key type makes it impossible by construction.

## Rule of thumb

If removing the restriction would make the UI **busier or noisier**, suspect design.
If removing it would only make the UI **smoother**, suspect a webOS workaround.
If removing it changes nothing a user could ever see, suspect dead code — and say so.
