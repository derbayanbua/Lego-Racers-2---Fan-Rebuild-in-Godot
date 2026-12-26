// Radtabelle der Autos - aus dem Original-Programmcode, nicht aus Datendateien.
// Quelle (REA/Ghidra headless, nur lesend):
//   FUN_00466470  statischer Initialisierer: schreibt Eintraege 0..19 direkt und
//                 setzt 20..39 ueber FUN_00467380(this=Eintrag, Modell, A, B, C);
//                 Zieleintrag je Aufruf aus "mov ecx, imm32" im Maschinencode belegt.
//   FUN_0046a200  Chassisname -> Chassis-ID (Zeigerfeld 0x546b94, 41 Namen)
//   FUN_0046a500  Radplatzierung je Auto (Chassis-ID aus CCD +8)
//   FUN_00440720 / FUN_00467de0  Radmodelle: 14 Pfade zu 0x80 B ab 0x56d998
// Eintrag (10 x 4 B): [0] Radmodell (>= 9: keine Raeder - Ketten/Kufen),
//   [1..3] A = Mitte (x, y = Radhoehe, z), [4..6] B = (halbe Spur, -, halber Radstand),
//   [7..9] C (in der Platzierung nicht gelesen).
export const WHEEL_MODELS = [
  'Game Data/Arctic/Cars/Models/buggy_wheel.MD2',
  'Game Data/objects/bricks/adventures/wheel jeep.MD2',
  'Game Data/objects/bricks/car_craze/wheels/chill_wheel.MD2',
  'Game Data/objects/bricks/car_craze/wheels/freeze_wheel.MD2',
  'Game Data/objects/bricks/car_craze/wheels/lightor_wheel.MD2',
  'Game Data/objects/bricks/car_craze/wheels/warrior_wheel.MD2',
  'Game Data/objects/bricks/car_craze/wheels/duster_wheel.MD2',
  'Game Data/objects/bricks/car_craze/wheels/ghost_wheel.MD2',
  'Game Data/objects/bricks/car_craze/wheels/snake_wheel.MD2',
  'Game Data/Arctic/Cars/Models/buggy_wheel.MD2', 'Game Data/Arctic/Cars/Models/buggy_wheel.MD2',
  'Game Data/Arctic/Cars/Models/buggy_wheel.MD2', 'Game Data/Arctic/Cars/Models/buggy_wheel.MD2',
  'Game Data/Arctic/Cars/Models/buggy_wheel.MD2'];

// [Radmodell, A, B, C] je Chassis-ID 0..39
export const WHEEL_TABLE = [
  [0, [0, 0, 0], [0.8, 0, 1.2], [0, 0, 0]], [0, [0, -0.05, 0], [0.8, 0, 0.8], [0, 0, 0]],
  [0, [0, -0.05, 0], [0.8, 0, 1.2], [0, 0, 0]], [0, [0, 0.2, 0], [0.8, 0, 1.2], [0, -0.1, 0]],
  [0, [0, -0.05, 0], [0.8, 0, 0.8], [0, 0, 0]], [0, [0, 0.1, 0], [0.8, 0, 2], [0, 0, 0]],
  [0, [0, -0.05, 0], [0.8, 0, 1.6], [0, 0, 0]], [0, [0, 0, 0], [1.4, 0, 1.6], [0, 0, 0]],
  [9, [0, 0, 0], [0.8, 0, 1.5], [0, -0.3, 0]], [11, [0, 0, 0], [0.8, 0, 1.5], [0, -0.4, 0]],
  [0, [0, 0, 0], [0.9, 0, 1], [0, 0, 0]], [12, [0, 0, 0], [0.8, 0, 1.5], [0, -0.3, 0]],
  [12, [0, 0, 0], [0.8, 0, 1.5], [0, -0.3, 0]], [11, [0, 0, 0], [0.8, 0, 1.5], [0, -0.4, 0]],
  [10, [0, 0, 0], [0.8, 0, 1.5], [0, -0.4, 0]], [12, [0, 0, 0], [0.8, 0, 1.5], [0, -0.3, 0]],
  [1, [0, 0.2, 0], [1, 0, 1.6], [0, 0, 0]], [1, [0, 0.2, 0], [1, 0, 1.6], [0, 0, 0]],
  [12, [0, 0, 0], [1.6, 0, 1.5], [0, -0.3, 0]], [1, [0, 0.2, 0.5], [1, 0, 1.6], [0, 0, 0]],
  [1, [0, 0.1, 0.1], [1, 0, 1.6], [0, 0, 0]], [1, [0, 0, 0], [1, 0, 1.6], [0, 0, 0]],
  [12, [0, 0, 0], [1.6, 0, 1.5], [0, -0.4, 0]], [1, [0, 0.1, 0], [1, 0, 2.2], [0, 0, 0]],
  [0, [0, -0.05, 0.2], [0.8, 0, 1.2], [0, 0, 0]], [0, [0, 0, 0.4], [0.8, 0, 1.1], [0, 0, 0]],
  [0, [0, 0, 0], [0.8, 0, 1.5], [0, 0, 0]], [0, [0, 0, 0], [0.8, 0, 1.5], [0, 0, 0]],
  [13, [0, 0, 0], [1.2, 0, 1.6], [0, 0, 0]], [13, [0, 0, 0], [1.2, 0, 1.6], [0, 0, 0]],
  [13, [0, 0, 0], [1.2, 0, 1.6], [0, 0, 0]], [0, [0, 0.1, 0], [0.8, 0, 0.8], [0, 0, 0]],
  [2, [0, -0.1, 0], [0.7, 0, 0.8], [0, -0.1, 0]], [6, [0, -0.1, 0], [0.7, 0, 0.8], [0, -0.1, 0]],
  [3, [0, -0.1, 0], [0.7, 0, 0.8], [0, -0.1, 0]], [7, [0, -0.1, 0], [0.7, 0, 0.8], [0, -0.1, 0]],
  [4, [0, -0.1, 0], [0.7, 0, 0.8], [0, -0.1, 0]], [8, [0, -0.1, 0], [0.7, 0, 0.8], [0, -0.1, 0]],
  [5, [0, -0.1, 0], [0.7, 0, 0.8], [0, 0.1, 0]], [0, [0, 0, -0.825], [1.1, 0, 1.275], [0, 0, 0]]];

// Vier Raeder nach FUN_0046a500. Rueckgabe [] wenn Modell >= 9.
// Index i: Standard (Modell <2 oder >8): 0 (-x,+z) 1 (+x,+z) 2 (-x,-z) 3 (+x,-z);
// Car-Craze-Raeder (2..8): 0 (+x,+z) 1 (-x,+z) 2 (+x,-z) 3 (-x,-z).
// Gerade Indizes um 180 Grad um Y gedreht (Quaternion [0,1,0,0]), ungerade wie das Auto.
export function wheelsFor(chassisId) {
  const e = WHEEL_TABLE[chassisId];
  if (!e || e[0] >= 9) return [];
  const [m, [cx, y, cz], [dx, , dz]] = e;
  const craze = m >= 2 && m <= 8;
  const sx = craze ? [1, -1, 1, -1] : [-1, 1, -1, 1], sz = [1, 1, -1, -1];
  return [0, 1, 2, 3].map(i => ({index: i, model: WHEEL_MODELS[m], model_index: m,
    position: [cx + sx[i] * dx, y, cz + sz[i] * dz], quaternion: i % 2 === 0 ? [0, 1, 0, 0] : [0, 0, 0, 1]}));
}
