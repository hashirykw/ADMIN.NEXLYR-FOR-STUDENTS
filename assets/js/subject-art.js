// The picture and card colour of every syllabus. Shared by the home page, past papers, the paper room and the portals.
(function () {
  const A = { O1123: "inkpen pa", O2010: "openbook cy", O4024: "solids pa", O4037: "integral ink", O4040: "dice cy", O5054: "atom pa", O5070: "flask pa", O5090: "dna ink", O5129: "scope cy", O2210: "laptop ink", O7115: "briefcase pa", O7707: "ledger pa", O2281: "scale ink", O7100: "parcel cy", O2058: "mosque pa", O2059: "moonstar ink", O3248: "scroll cy", O2217: "globe ink", O2147: "hourglass ink", O2251: "people pa", O5014: "plant pa", O2069: "perspective cy", O3180: "lantern ink", O3015: "eiffel pa",
    A9093: "inkpen cy", A9695: "books ink", A9709: "graph cy", A9231: "integral ink", A9702: "cradle ink", A9701: "molecule ink", A9700: "scope pa", A9618: "chip ink", A9626: "screen cy", A9609: "tower ink", A9706: "ledger cy", A9708: "growth pa", A9990: "brain pa", A9699: "people cy", A9696: "mountain pa", A9489: "column cy", A9084: "gavel ink", A9488: "lantern ink", A9686: "scroll pa", A9239: "perspective pa", A9607: "camera ink", A9395: "travel pa" };
  const get = (level, code) => { const [i, t] = (A[level + code] || "books ink").split(" "); return { src: `/assets/img/models/${i}.webp`, tone: t }; };
  (typeof window === "undefined" ? globalThis : window).NX_ART = { get };
})();
