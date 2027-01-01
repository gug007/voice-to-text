/** `aria-current` for a nav link: this page, or else the section this page is in. */
export function navCurrent(href: string, current?: string, parent?: string): "page" | "true" | undefined {
  if (href === current) return "page";
  return href === parent ? "true" : undefined;
}
