// This repo is public, so a client's look and name never go into a page built from the laptop's styles.
import { readFileSync, writeFileSync } from 'node:fs'
const file = process.argv[2]
const clients = ['wockhardt']
let page = readFileSync(file, 'utf8')
for (const name of clients) page = page.replace(new RegExp(`[^{}]*\\[data-look(-scope)?="?${name}"?\\][^{}]*\\{[^{}]*\\}`, 'g'), '')
const left = clients.filter((name) => page.toLowerCase().includes(name))
if (left.length) throw new Error(`${file} still names a client (${left.length})`)
writeFileSync(file, page)
