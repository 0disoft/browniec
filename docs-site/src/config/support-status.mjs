/**
 * Single source of truth for Brownie C's verified support snapshot,
 * ABI 5 rule SDK limits, and legacy public browniec CLI caps.
 * Validated across all locale status-and-limits pages by scripts/check-navigation.mjs.
 */
export const supportStatus = {
	baseline: {
		date: '2026-12-22',
		commit: 'b2e7fdd0',
		version: '3.70.0',
		abi: '5',
		costModel: 'brownie.fuel/4',
		fairyVersion: 'v3.30.0',
		devFairyVersion: 'v4.38.0',
	},
	abi6: {
		version: '4.1.0',
		abi: '6',
		costModel: 'Fuel 5',
		date: '2026-12-24',
		commit: 'b399e5ac',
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
	legacyLimits: {
		sourceFileCount: '1',
		projectSourcesDefault: '16',
		projectSourcesMax: '32',
		sourceMaxBytes: '4096',
		sourceMaxTokens: '1024',
		maxFunctions: '16',
		globalRegisters: '128',
		vmInstructions: '256',
		maxCallFrames: '32',
		aggregateSites: '16',
		maxArrayElements: '4096',
		arenaKiB: '64',
		defaultFuel: '256',
		maxFuel: '16000000',
	},
	requiredTokens: ['3.70.0', 'ABI 5', 'brownie.fuel/4', 'v3.30.0', 'libbrownie.so.5'],
};
