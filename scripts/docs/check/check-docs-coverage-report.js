#!/usr/bin/env node

/**
 * Documentation Coverage Report
 *
 * Analyzes docs/api.json (written by `npm run docs:generate`) to show coverage
 * statistics and identify areas that need better documentation. A module's
 * counts include the members of the types it defines; the shared types under
 * `types` are listed as their own row.
 */

const fs = require('fs');
const path = require('path');

const API_FILE = path.join(__dirname, '..', '..', '..', 'docs', 'api.json');

function isDocumented(item) {
    return typeof item.description === 'string' && item.description.trim().length > 0;
}

function count(members) {
    return { total: members.length, documented: members.filter(isDocumented).length };
}

function analyze(name, owners) {
    const methods = owners.flatMap(o => o.methods ?? []);
    const properties = owners.flatMap(o => o.properties ?? []);
    return { name, methods: count(methods), properties: count(properties) };
}

function calculateCoverage(documented, total) {
    if (total === 0) return 100;
    return Math.round((documented / total) * 100);
}

function format({ documented, total }) {
    return `${documented}/${total} (${calculateCoverage(documented, total)}%)`;
}

function main() {
    console.log('Documentation Coverage Report');
    console.log('============================\n');

    if (!fs.existsSync(API_FILE)) {
        console.error('Error: Documentation not generated. Run: npm run docs:generate');
        process.exit(1);
    }

    const api = JSON.parse(fs.readFileSync(API_FILE, 'utf8'));
    const allStats = api.modules.map(m => analyze(m.name, [m, ...(m.types ?? [])]));
    if ((api.types ?? []).length > 0) {
        allStats.push(analyze('(shared types)', api.types));
    }

    const totals = {
        methods: { total: 0, documented: 0 },
        properties: { total: 0, documented: 0 },
    };
    for (const stats of allStats) {
        for (const kind of ['methods', 'properties']) {
            totals[kind].total += stats[kind].total;
            totals[kind].documented += stats[kind].documented;
        }
    }

    console.log('Module Breakdown:');
    console.log('-'.repeat(80));
    console.log('Module              Methods          Properties');
    console.log('-'.repeat(80));
    for (const stats of allStats) {
        console.log(`${stats.name.padEnd(20)} ${format(stats.methods).padEnd(16)} ${format(stats.properties)}`);
    }

    console.log('-'.repeat(80));
    console.log('\nOverall Summary:');
    console.log('-'.repeat(80));
    console.log(`Methods:     ${format(totals.methods)}`);
    console.log(`Properties:  ${format(totals.properties)}`);

    const overallCov = calculateCoverage(
        totals.methods.documented + totals.properties.documented,
        totals.methods.total + totals.properties.total
    );
    console.log(`\nTotal:       ${totals.methods.documented + totals.properties.documented}/${totals.methods.total + totals.properties.total} (${overallCov}%)`);
    console.log('-'.repeat(80));

    if (overallCov < 80) {
        console.log('\n⚠️  Documentation coverage is below 80%');
        console.log('Consider adding documentation to:');
        for (const stats of allStats) {
            const modCov = calculateCoverage(
                stats.methods.documented + stats.properties.documented,
                stats.methods.total + stats.properties.total
            );
            if (modCov < 70) {
                console.log(`  - ${stats.name} (${modCov}% coverage)`);
            }
        }
    } else {
        console.log('\n✅ Good documentation coverage!');
    }
}

main();
