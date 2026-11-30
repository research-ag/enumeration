/// Tests that `Enumeration<Blob>` and `BlobEnumeration` values, whose types
/// coincide, can be used with the functions of either module.
///
/// Copyright: 2023 - 2026 MR Research AG

import { Enumeration; BlobEnumeration } "../src";
import Blob "mo:core/Blob";

// an empty `Enumeration<Blob>` used with `BlobEnumeration` (e.g. a stable
// variable whose declared type is switched from one to the other)
do {
  let e : BlobEnumeration.BlobEnumeration = Enumeration.empty<Blob>();
  assert (BlobEnumeration.insert(e, "abc") == (true, 0));
  assert (BlobEnumeration.add(e, "aaa") == 1);
  assert (BlobEnumeration.lookup(e, "abc") == ?0);
  assert (Enumeration.lookup<Blob>(e, Blob.compare, "aaa") == ?1);
};

// an empty `BlobEnumeration` used with `Enumeration`
do {
  let e : Enumeration.Enumeration<Blob> = BlobEnumeration.empty();
  assert (Enumeration.insert<Blob>(e, Blob.compare, "abc") == (true, 0));
  assert (Enumeration.add<Blob>(e, Blob.compare, "aaa") == 1);
  assert (BlobEnumeration.lookup(e, "aaa") == ?1);
  assert (Enumeration.lookup<Blob>(e, Blob.compare, "abc") == ?0);
};
