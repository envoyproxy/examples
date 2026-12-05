#!/usr/bin/env node

// Generate `direct_response` routes for the files of a built app, and add them
// to an xDS config.
//
//   routes.mjs <template> <output> [<assets>]
//
// The template is YAML. The output is written as JSON (which is also YAML),
// and moved into place, which is what Envoy watches for.

import { readdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { extname, join, relative } from 'node:path'

// This is run from the directory of the app, which is where its packages are.
const require = createRequire(join(process.cwd(), 'package.json'))
const yaml = require('js-yaml')

const MIME_TYPES = {
  '.js': 'text/javascript',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.css': 'text/css',
  '.html': 'text/html',
  '.txt': 'text/plain',
  '.xml': 'application/xml',
  '.json': 'application/json',
  '.pdf': 'application/pdf',
  '.zip': 'application/zip',
  '.tar': 'application/x-tar',
  '.gz': 'application/gzip'
}

const [template, output, assets = 'dist'] = process.argv.slice(2)
if (template === undefined || output === undefined) {
  console.error('Usage: routes.mjs <template> <output> [<assets>]')
  process.exit(1)
}

// The app is served from `/`, with its index for any path that is not a file.
const route = (asset) => ({
  match: asset === '/index.html' ? { prefix: '/' } : { path: asset },
  direct_response: {
    status: 200,
    body: { filename: `/var/www/html${asset}` }
  },
  response_headers_to_add: [{
    header: {
      key: 'Content-Type',
      value: MIME_TYPES[extname(asset)] ?? 'application/octet-stream'
    }
  }]
})

const files = readdirSync(assets, { recursive: true, withFileTypes: true })
  .filter(entry => entry.isFile())
  .map(entry => `/${relative(assets, join(entry.parentPath, entry.name))}`)
  .sort()

// The route for the index matches every path, so it has to be the last.
const routes = [
  ...files.filter(asset => asset !== '/index.html'),
  ...files.filter(asset => asset === '/index.html')
].map(route)

const config = yaml.load(readFileSync(template, 'utf8'))
const virtualHost = config
  .resources[0]
  .filter_chains[0]
  .filters[0]
  .typed_config
  .route_config
  .virtual_hosts[0]
virtualHost.routes = routes

const update = `${output}.update`
writeFileSync(update, `${JSON.stringify(config, null, 2)}\n`)
renameSync(update, output)
