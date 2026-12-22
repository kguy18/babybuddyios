// Tests for the listing logic in asc.mjs: what reaches App Store Connect, and what never should.
import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { adoptCreated, describeStep, listingFiles, listingPlan, parseArgs, readListing } from './asc.mjs'

const FULL = {
  'name.txt': 'Baby Buddy Companion', 'privacy_url.txt': 'https://example.com/privacy',
  'description.txt': 'Logs the day.', 'keywords.txt': 'newborn,nap', 'support_url.txt': 'https://example.com/support',
}

function folder(locales) {
  const dir = mkdtempSync(join(tmpdir(), 'listing-'))
  for (const [locale, files] of Object.entries(locales)) {
    mkdirSync(join(dir, locale))
    for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, locale, name), `${text}\n`)
  }
  writeFileSync(join(dir, 'README.md'), 'not a locale')
  return dir
}

const remote = (locale, appInfo, version) => ({
  appInfo: appInfo ? { [locale]: { id: 'ai', attributes: { locale, ...appInfo } } } : {},
  version: version ? { [locale]: { id: 'v', attributes: { locale, ...version } } } : {},
})

test('readListing splits each locale into App Information and version fields', () => {
  const { locales, errors } = readListing(folder({ 'en-US': FULL }))
  assert.deepEqual(errors, [])
  assert.deepEqual(locales['en-US'].appInfo, { name: 'Baby Buddy Companion', privacyPolicyUrl: 'https://example.com/privacy' })
  assert.equal(locales['en-US'].version.keywords, 'newborn,nap')
})

test('readListing refuses a folder Apple would refuse, before anything is sent', () => {
  const { errors } = readListing(folder({
    'en-US': { ...FULL, 'subtitle.txt': 'x'.repeat(31), 'keywords.txt': 'newborn, nap', 'support_url.txt': 'example.com', 'subtitel.txt': 'typo' },
    English: FULL,
  }))
  assert.equal(errors.length, 5)
  assert.match(errors.join('\n'), /English: not an App Store Connect locale/)
  assert.match(errors.join('\n'), /subtitle.txt: 31 characters, over Apple's 30/)
  assert.match(errors.join('\n'), /subtitel.txt: not a listing file/)
})

test('readListing counts keywords in bytes, as Apple does', () => {
  // 51 characters but 102 bytes: under a character count, over Apple's limit.
  const { errors } = readListing(folder({ 'fr-FR': { ...FULL, 'keywords.txt': 'é'.repeat(51) } }))
  assert.deepEqual(errors, ["fr-FR/keywords.txt: 102 bytes, over Apple's 100"])
})

test('an English-only app sends only the English fields that differ', () => {
  const { locales } = readListing(folder({ 'en-US': { ...FULL, 'subtitle.txt': 'New subtitle' } }))
  const steps = listingPlan(locales, remote('en-US',
    { name: 'Baby Buddy Companion', subtitle: 'Old subtitle', privacyPolicyUrl: 'https://example.com/privacy' },
    { description: 'Logs the day.\n', keywords: 'newborn,nap', supportUrl: 'https://example.com/support' }))
  assert.deepEqual(steps.map(({ op, on, attributes }) => [op, on, attributes]), [['update', 'appInfo', { subtitle: 'New subtitle' }]])
})

test('a new language folder adds the language on both records, with What\'s New', () => {
  const { locales } = readListing(folder({ 'de-DE': FULL }))
  const steps = listingPlan(locales, remote('en-US', {}, {}), { whatsNew: '#New\n- Things' })
  assert.deepEqual(steps.map((s) => [s.op, s.on, s.locale]), [['create', 'appInfo', 'de-DE'], ['create', 'version', 'de-DE']])
  assert.equal(steps[1].attributes.whatsNew, '#New\n- Things')
  assert.equal(steps[0].attributes.whatsNew, undefined)
})

test('a new language Apple already made on the version is updated with every planned field', () => {
  const { locales } = readListing(folder({ 'de-DE': FULL }))
  const [appInfo, version] = listingPlan(locales, remote('en-US', {}, {}), { whatsNew: '#New\n- Things' })
  assert.equal(adoptCreated(appInfo, undefined), appInfo)
  const step = adoptCreated(version, { id: 'apple-made', attributes: { locale: 'de-DE' } })
  assert.deepEqual([step.op, step.id], ['update', 'apple-made'])
  assert.equal(step.attributes.whatsNew, '#New\n- Things')
  assert.equal(step.attributes.description, 'Logs the day.')
  assert.equal(step.attributes.locale, undefined)
})

test('a new language missing a required file stops the whole run', () => {
  const { 'keywords.txt': _, ...partial } = FULL
  const { locales } = readListing(folder({ 'de-DE': partial }))
  assert.throws(() => listingPlan(locales, remote('en-US', {}, {})), /de-DE: a new language needs keywords.txt/)
})

test('a language App Store Connect has and the folder does not is left alone', () => {
  const { locales } = readListing(folder({ 'en-US': FULL }))
  const steps = listingPlan(locales, { appInfo: { 'fr-FR': { id: 'f', attributes: { name: 'Ancien' } } }, version: {} })
  assert.ok(steps.every((s) => s.locale === 'en-US'))
})

test('a new app name is called out in the summary', () => {
  const [step] = listingPlan({ 'en-US': { appInfo: { name: 'New Name' }, version: {} } }, remote('en-US', { name: 'Old Name' }, {}))
  assert.match(describeStep(step), /THE APP'S NAME CHANGES in en-US, from "Old Name" to "New Name"/)
})

test('listing takes only --dry-run after the version', () => {
  assert.deepEqual(parseArgs(['listing', '1.7.0', '--dry-run']).args, ['1.7.0', '--dry-run'])
  assert.throws(() => parseArgs(['listing', '1.7.0', '--yes']))
  assert.deepEqual(parseArgs(['status', '1.7.0', '--json']).args, ['1.7.0', '--json'])
})

test('a folder written by listing-pull sends nothing back', () => {
  const appInfo = { locale: 'en-US', name: 'Baby Buddy Companion', subtitle: 'Track it', privacyPolicyUrl: 'https://example.com/privacy', privacyPolicyText: null }
  const version = { locale: 'en-US', description: 'Logs the day.\n', keywords: 'newborn,nap', supportUrl: 'https://example.com/support', marketingUrl: null, whatsNew: '#New' }
  const { locales, errors } = readListing(folder({ 'en-US': Object.fromEntries(listingFiles(appInfo, version)) }))
  assert.deepEqual(errors, [])
  assert.deepEqual(listingPlan(locales, remote('en-US', appInfo, version)), [])
})
