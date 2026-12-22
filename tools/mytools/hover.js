// A finger leaves the thing under it "hovered" until the next touch, so a card he didn't press stayed grey. Every rule that waits for a
// pointer over it is kept for a screen that has one (a trackpad on the iPad).
export const touchCss = (css) => css.replace(/([^{};]*:hover[^{}]*)\{([^{}]*)\}/g, '@media (hover: hover){$1{$2}}');
/** the same in a page's own <style> parts */
export const touchPage = (page) => page.replace(/(<style[^>]*>)([\s\S]*?)(<\/style>)/gi, (_, a, css, b) => a + touchCss(css) + b);
