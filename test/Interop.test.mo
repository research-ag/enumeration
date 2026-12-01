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

// an empty enumeration in the form that `BlobEnumeration.empty` created in
// earlier versions (one empty reserve slot), as found in stable variables
do {
  let mk = func() : BlobEnumeration.BlobEnumeration = {
    var array = [var ""] : [var Blob];
    var size_ = 0;
    var tree = null;
  };
  let a = mk();
  assert (BlobEnumeration.insert(a, "abc") == (true, 0));
  assert (BlobEnumeration.add(a, "aaa") == 1);
  assert (BlobEnumeration.lookup(a, "aaa") == ?1);
  let b = mk();
  assert (Enumeration.insert<Blob>(b, Blob.compare, "abc") == (true, 0));
  assert (Enumeration.add<Blob>(b, Blob.compare, "aaa") == 1);
  assert (Enumeration.lookup<Blob>(b, Blob.compare, "aaa") == ?1);
};

// both modules create the same empty value
do {
  assert (BlobEnumeration.empty().array.size() == 0);
  assert (Enumeration.empty<Blob>().array.size() == 0);
};
