"use client";

import { useEffect, useState } from "react";

import styles from "./page-rail.module.css";

type PageRailProps = {
  /** The page's sections in order; each `id` is on a <section> inside this rail's parent. */
  sections: readonly { id: string; label: string }[];
};

/**
 * "On this page", in the empty right margin of a wide screen. It stays in view while its
 * parent (`position: relative`) scrolls by, and marks the section being read. Narrow screens
 * hide it, so the page gives them the same list folded under its introduction.
 */
export function PageRail({ sections }: PageRailProps) {
  const [current, setCurrent] = useState(sections[0]?.id);

  useEffect(() => {
    // The section that crosses a line 30% down the window is the one being read.
    const io = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) setCurrent(entry.target.id);
        }
      },
      { rootMargin: "-30% 0px -69% 0px" },
    );
    for (const { id } of sections) {
      const section = document.getElementById(id);
      if (section) io.observe(section);
    }
    return () => io.disconnect();
  }, [sections]);

  return (
    <div className={styles.rail}>
      <nav className={styles.nav} aria-labelledby="page-rail-title">
        <p className={styles.title} id="page-rail-title">On this page</p>
        <ol role="list">
          {sections.map(({ id, label }) => (
            <li key={id}>
              <a href={`#${id}`} aria-current={id === current ? "true" : undefined}>{label}</a>
            </li>
          ))}
        </ol>
      </nav>
    </div>
  );
}
