window.reelMapIcons = {
  Tree:
    '<path d="M60 13V27M19 38V27H101V38M60 27V38M19 48V59M60 48V59"/><rect x="44" y="2" width="32" height="13" rx="3"/>' +
    [4, 45, 86].map((x) => '<rect x="' + x + '" y="36" width="30" height="12" rx="3"/>').join('') +
    '<rect x="4" y="57" width="30" height="9" rx="3"/><rect x="45" y="57" width="30" height="9" rx="3"/>',
  Radial:
    Array.from(
      { length: 8 },
      (_, i) =>
        '<g transform="rotate(' + 45 * i + ' 60 35)"><path d="M60 35V8"/><circle cx="60" cy="8" r="5"/></g>',
    ).join('') + '<circle cx="60" cy="35" r="12" fill="#466586"/>',
  Bridge:
    '<path d="M4 18H47L60 35L73 18H116M4 52H47L60 35L73 52H116"/>' +
    [5, 78]
      .map(
        (x) =>
          '<rect x="' +
          x +
          '" y="9" width="37" height="17" rx="4"/><rect x="' +
          x +
          '" y="44" width="37" height="17" rx="4"/>',
      )
      .join(''),
  Matrix:
    '<path d="M8 5H112V65H8ZM8 20H112M8 35H112M8 50H112M34 5V65M60 5V65M86 5V65"/><path d="M8 5H112V20H8Z" fill="#d0e2f1"/>',
  Spectrum:
    '<path d="M3 35H117M21 14V35M53 35V58M87 14V35"/>' +
    [21, 53, 87].map((x) => '<circle cx="' + x + '" cy="35" r="4" fill="#366081"/>').join('') +
    '<path d="M5 10H36M36 62H70M71 10H103"/>',
  Loop:
    '<path d="M60 7L104 35 60 63 16 35Z"/>' +
    [
      [60, 7],
      [104, 35],
      [60, 63],
      [16, 35],
    ]
      .map(([x, y]) => '<rect x="' + (x - 14) + '" y="' + (y - 6) + '" width="28" height="12" rx="4"/>')
      .join('') +
    '<circle cx="60" cy="35" r="8" fill="#345775"/>',
  Flow:
    '<path d="M13 21H104V53H13"/>' +
    [2, 48, 94]
      .map(
        (x) =>
          '<rect x="' +
          x +
          '" y="14" width="24" height="14" rx="4"/><rect x="' +
          x +
          '" y="46" width="24" height="14" rx="4"/>',
      )
      .join(''),
};
