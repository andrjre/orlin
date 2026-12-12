// Runs a function from a marked block of the phone page on a fixture, so tests
// can check the phone and the Mac compute the same thing:
//   node tool/web_core.mjs <block> <function> fixture.json
// <block> is the name in "// <block> ... // </block>" in web/index.html; the
// fixture is {"calls": [[arg, ...], ...]}; prints the results as JSON.
import { readFileSync } from 'node:fs';
const [block, fnName, fixture] = process.argv.slice(2);
const html = readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
const core = html.match(new RegExp(`// <${block}>[\\s\\S]*?// </${block}>`))[0];
const fn = name => html.match(new RegExp(`\\nfunction ${name}\\([\\s\\S]*?\\n}\\n`))[0];
const helpers = ['addDays', 'daysBetween', 'weekdayUTC', 'hAt', 'hDone', 'hGoalHit', 'habitKind'].map(fn).join('\n');
const f = new Function(helpers + core + `\nreturn ${fnName};`)();
const { calls } = JSON.parse(readFileSync(fixture, 'utf8'));
console.log(JSON.stringify(calls.map(a => f(...a))));
