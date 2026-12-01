"use client";

import { useState } from "react";
import type { ReactNode } from "react";

/* The cloud models list with its phone-only fold. Every width renders the same
 * items; at ≤640px `.cloud__grid[data-folded]` hides the `.cm--extra` ones and
 * shows the toggle (globals.css). Server HTML starts folded so phones don't
 * shift after hydration; without JavaScript the noscript block in
 * app/layout.tsx unfolds the list and drops the toggle. */
export function CloudModelList({ id, total, children }: { id: string; total: number; children: ReactNode }) {
  const [open, setOpen] = useState(false);

  return (
    <>
      <ul className="cloud__grid" role="list" id={id} data-folded={open ? undefined : ""}>
        {children}
      </ul>
      <button
        type="button"
        className="btn btn--ghost cloud__more"
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen((value) => !value)}
      >
        {open ? "Show fewer cloud models" : `Show all ${total} cloud models`}
      </button>
    </>
  );
}
