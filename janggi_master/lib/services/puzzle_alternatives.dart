/// Additional practice lines found after the catalog's original depth-8
/// search. Each opening forces mate in three against every legal reply.
/// Both janggi and janggimodern replay the sample continuations to mate.
/// Match the exact position and objective, never a reused feed ID or title.
List<String>? alternativeMateLine({
  required String? fen,
  required List<String> primary,
  required String opening,
}) {
  if (fen != '2bar4/1R3a3/3kb3R/2N1p4/6p2/9/P6P1/4C2C1/3AK4/5AN2 w - - 3 14' ||
      primary.join(' ') != 'b9b8 d8e9 b8e8 e9f10 i8i10') {
    return null;
  }
  const lines = <String, List<String>>{
    'i8i9': ['i8i9', 'e10f10', 'b9b8', 'd8e9', 'b8e8'],
    'b9f9': ['b9f9', 'e10e9', 'i8e8', 'e9e8', 'c7b9'],
    'h3h8': ['h3h8', 'e8h10', 'b9d9', 'd10d9', 'c7b9'],
  };
  return lines[opening];
}
