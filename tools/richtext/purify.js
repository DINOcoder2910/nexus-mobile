// DOMPurify's place in the iPad's richcore.js (tools/richtext/build.mjs): JavaScriptCore has no page to clean HTML in, and the HTML
// is the mail he writes himself (the compose box's markdown through the laptop's mail/mailhtml.ts). Scripts, frames, styles and
// event attributes come out; javascript: links lose their address.
export default {
  sanitize(html) {
    return String(html)
      .replace(/<(script|style|iframe|object|embed)\b[\s\S]*?<\/\1\s*>/gi, '')
      .replace(/<(script|style|iframe|object|embed|link|meta)\b[^>]*>/gi, '')
      .replace(/\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/gi, '')
      .replace(/(href|src)\s*=\s*("|')\s*javascript:[^"']*\2/gi, '$1=$2#$2');
  },
};
