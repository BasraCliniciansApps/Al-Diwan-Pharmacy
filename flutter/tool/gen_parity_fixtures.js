// The parity states of parity/states.js as JSON, for test/parity_test.dart.
//   node flutter/tool/gen_parity_fixtures.js
const fs = require('fs'), path = require('path');
const S = require('../parity/states.js');
fs.writeFileSync(path.join(__dirname, '../parity/fixtures.json'), JSON.stringify(S, null, 1) + '\n');
