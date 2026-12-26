/**
 * Single source of truth for Brownie C's current verified SDK limits
 * (ABI 5 rule SDK and isolated ABI 6 development SDK).
 * Validated across all locale status-and-limits pages by scripts/check-navigation.mjs.
 */
export const supportStatus = {
	baseline: {
		date: '2026-12-22',
		commit: 'b2e7fdd0',
		version: '3.70.0',
		abi: '5',
		costModel: 'brownie.fuel/4',
		fairyVersion: 'v4.38.0',
	},
	abi6: {
		version: '4.9.0',
		abi: '6',
		costModel: 'Fuel 5',
		date: '2026-12-26',
		commit: '28012d0a',
	},
	abi5Limits: {
		sourceBytes: '65536',
		functions: '128',
		parameters: '8',
		locals: '512',
		arrayElements: '1024',
		instructions: '4096',
		layouts: '64',
		layoutFields: '512',
		fuel: '16000000',
		deadlineMs: '60000',
		inputBytes: '1048576',
		batchRows: '4096',
	},
	requiredTokens: [
		'4.9.0',
		'ABI 6',
		'Fuel 5',
		'28012d0a',
		'3.70.0',
		'ABI 5',
		'brownie.fuel/4',
		'v4.38.0',
		'libbrownie.so.5',
		'libbrownie.so.6',
	],
};
