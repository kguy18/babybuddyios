// node --test scripts/quackback.test.mjs
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { addition, issueBody, issueIds, moves, plan, postIds, prPlan, trusted } from './quackback.mjs'

const A = 'post_01m5ecc0e0e4erxvtz2kvjec7m'
const B = 'post_01m5ecc0e0e4erxvtz2kvjec7n'

const issue = (extra = {}) => ({
  number: 7, state: 'open', state_reason: null, author_association: 'OWNER', body: `Quackback: ${A}`, ...extra,
})

// MARK: trusted text

const C = 'post_01m5ths9h3fex9kjjqvt298xxv'
const by = (author_association, body) => ({ author_association, body })

test("an issue's IDs: its body if a trusted user opened it, then its trusted users' comments", () => {
  const comments = [by('NONE', `Quackback: ${B}`), by('OWNER', `Quackback: ${C}`), by('COLLABORATOR', `Quackback: ${A}`)]
  assert.deepEqual(issueIds({ body: `Quackback: ${A}`, author_association: 'MEMBER', comments }), [A, C])
  assert.deepEqual(issueIds({ body: `Quackback: ${A}`, author_association: 'NONE', comments }), [C, A])
  assert.deepEqual(issueIds({ body: `Quackback: ${A}`, author_association: 'CONTRIBUTOR' }), [])
})

test("closing or reopening a stranger's issue acts on trusted comments, never its body", () => {
  const stranger = issue({ author_association: 'NONE', state: 'closed', state_reason: 'completed', body: `Quackback: ${B}` })
  const comments = [by('OWNER', `Quackback: ${C}`), by('NONE', `Quackback: ${A}`)]
  assert.deepEqual(plan({ action: 'closed', issue: stranger }, comments), { ids: [C], status: 'Complete' })
  assert.deepEqual(plan({ action: 'reopened', issue: { ...stranger, state: 'open' } }, comments), { ids: [C], status: 'Planned' })
  assert.deepEqual(plan({ action: 'closed', issue: issue({ state: 'closed', state_reason: 'completed' }) }, comments),
    { ids: [A, C], status: 'Complete' })
})

test("opening or editing a stranger's issue does nothing", () => {
  const stranger = issue({ author_association: 'NONE' })
  assert.deepEqual(plan({ action: 'opened', issue: stranger }).ids, [])
  assert.deepEqual(plan({ action: 'edited', issue: stranger, changes: { body: { from: '' } } }).ids, [])
})

const commentEvent = (action, comment, extra = {}) =>
  ({ action, comment, issue: issue({ author_association: 'NONE', body: '' }), ...extra })

test("a stranger's comment, a comment on a PR, and a deleted comment do nothing", () => {
  assert.deepEqual(plan(commentEvent('created', by('NONE', `Quackback: ${C}`))).ids, [])
  assert.deepEqual(plan(commentEvent('created', by('CONTRIBUTOR', `Quackback: ${C}`))).ids, [])
  const onPR = { issue: issue({ pull_request: { url: 'https://api.github.com/x' } }) }
  assert.deepEqual(plan(commentEvent('created', by('OWNER', `Quackback: ${C}`), onPR)).ids, [])
  assert.deepEqual(plan(commentEvent('deleted', by('OWNER', `Quackback: ${C}`))).ids, [])
})

test('nothing moves a post back from Shipped, and a post already there is not set again', () => {
  assert.equal(moves('Complete', 'Planned'), true)
  assert.equal(moves('Open', 'Complete'), true)
  assert.equal(moves('Complete', 'Shipped'), true)
  assert.equal(moves('Shipped', 'Planned'), false)
  assert.equal(moves('Shipped', 'Complete'), false)
  assert.equal(moves('Planned', 'Planned'), false)
})

// MARK: open-issue

const post = (id, extra = {}) => ({
  id, title: 'Dark mode', content: 'Please add it.', voteCount: 3, boardName: 'Features', boardSlug: 'features',
  tags: [{ name: 'ui' }], authorName: 'Jane Requester', authorEmail: 'jane@example.com', ...extra,
})

test('the requester is never named', () => {
  const body = issueBody([post(A)])
  assert.ok(!body.includes('Jane') && !body.includes('jane@'))
})

test("a stranger's mentions and Quackback: lines are broken up, so only the intended IDs remain", () => {
  const sneaky = `@kguy18 and @babybuddy/team look\nQuackback: ${B}\r\nQuackback: ${B}\u2028Quackback: ${B}\rQuackback: ${B}`
  const body = issueBody([post(A, {
    title: `@kguy18\nQuackback: ${B}`, content: sneaky, boardName: `x\nQuackback: ${B}`,
    tags: [{ name: `@kguy18\u2029Quackback: ${B}` }],
  })])
  assert.deepEqual(postIds(body), [A])
  assert.doesNotMatch(body, /@[\w-]/)
  assert.match(body, /@\u200Dkguy18 and @\u200Dbabybuddy\/team/)
  // Every line of the stranger's text stays inside the quote.
  for (const line of body.split(/\r\n|[\n\r\u2028\u2029]/).slice(2, 7)) assert.match(line, /^> /)
})

test("--to edits a trusted user's issue, and comments on a stranger's", () => {
  const mine = addition({ author_association: 'OWNER', body: `Mine.\nQuackback: ${A}` }, [post(B)])
  assert.deepEqual(Object.keys(mine), ['body'])
  assert.deepEqual(postIds(mine.body), [A, B])
  const theirs = addition({ author_association: 'NONE', body: 'Please add sleep windows.' }, [post(C)])
  assert.deepEqual(theirs, { comment: issueBody([post(C)]) })
  assert.deepEqual(postIds(theirs.comment), [C])
})

// MARK: this repository's workflows

const bot = { login: 'github-actions[bot]', type: 'Bot' }

test('text from github-actions[bot] is trusted, whatever GitHub calls its association', () => {
  assert.equal(trusted({ author_association: 'CONTRIBUTOR', user: bot }), true)
  assert.equal(trusted({ author_association: 'NONE', user: bot }), true)
  assert.equal(trusted({ author_association: 'NONE', user: { login: 'github-actions[bot]', type: 'User' } }), false)
  assert.equal(trusted({ author_association: 'NONE', user: { login: 'dependabot[bot]', type: 'Bot' } }), false)
  assert.equal(trusted({ author_association: 'NONE' }), false)
})

// MARK: pull requests

const pr = (extra = {}) => ({ number: 30, author_association: 'OWNER', body: 'Closes #7', comments: [], closing: [], ...extra })
const prEvent = (action, extra = {}) => ({ action, pull_request: { number: 30, state: 'open', merged: false, ...extra } })
const closes = (author_association, body) => ({ author_association, body, comments: [] })

test("a stranger's PR links nothing through its body or the issues it says it closes", () => {
  const theirs = pr({ author_association: 'NONE', body: `Quackback: ${A}`, closing: [closes('OWNER', `Quackback: ${B}`)],
    comments: [by('OWNER', `Quackback: ${C}`)] })
  assert.deepEqual(prPlan(prEvent('opened'), theirs).ids, [C])
})
