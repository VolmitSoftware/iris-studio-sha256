// Multiplexor gameplay scenario for the full tool/browser.cjs Blank workflow.
// Use a clean launchvalley world at seed 1337 with test-valley installed.
export default {
  name: 'valley',
  description: 'Enter the exported world and inspect the edited block states at spawn.',
  async run(context) {
    const {bot, options: {assertionTimeoutMs}} = context;
    await context.step('Enter the exported dimension', async () => {
      await context.command('/iris tp launchvalley', /teleported.*launchvalley/i, assertionTimeoutMs);
      await context.command('/minecraft:data get entity @s Dimension', /iris:launchvalley/, assertionTimeoutMs);
    });
    await context.step('Verify the starter, frozen and dune layers', async () => {
      const deadline = Date.now() + assertionTimeoutMs;
      const seen = new Set();
      let stairs = false, logs = false;
      do {
        await context.sleep(250);
        const origin = bot.entity.position.floored();
        for (let x = -12; x <= 12; x++) {
          for (let z = -12; z <= 12; z++) {
            for (let y = 20; y >= -50; y--) {
              const block = bot.blockAt(origin.offset(x, y, z), false);
              if (!block || block.boundingBox === 'empty') continue;
              seen.add(block.name);
              if (block.name === 'oak_stairs') {
                const state = block.getProperties();
                stairs ||= state.facing === 'east' && String(state.waterlogged) === 'false';
              }
              if (block.name === 'oak_log') logs ||= block.getProperties().axis === 'x';
              break;
            }
          }
        }
        if (stairs && logs && seen.has('snow_block') && seen.has('packed_ice')) break;
      } while (Date.now() < deadline);
      console.log('Surface blocks', [...seen]);
      context.expect(bot.health > 0, 'Player did not survive arrival');
      context.expect(logs, 'Missing horizontal oak log surface');
      context.expect(stairs, 'Missing dry east-facing oak stairs');
      context.expect(seen.has('snow_block') && seen.has('packed_ice'), 'Missing frozen layers');
    });
  }
};
