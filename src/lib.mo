/// `Enumeration<K>` is a "set enumeration" of elements of type `K` called "keys".
///
/// A typical application is to assign permanent user numbers to principals.
///
/// The data structure is a map `Nat -> K` with the following properties:
/// * keys are not repeated, i.e. the map is injective
/// * keys are consecutively numbered (no gaps), i.e. if n keys are stored
///   then `[0,n) -> K` is bijective
/// * keys are numbered in the order they are added to the data structure
/// * keys cannot be deleted
/// * efficient inverse lookup `K -> Nat`
/// * doubles as a set implementation (without deletion)
///
/// The data structure is optimized primarily for memory efficiency
/// and secondarily for instruction efficiency.
///
/// Copyright: 2023 - 2026 MR Research AG
/// Main author: Andrii Stepanov (AStepanov25)
/// Contributors: Timo Hanke (timohanke), Yurii Pytomets (Pitometsu)

import Array "mo:core/Array";
import Blob "mo:core/Blob";
import Iter "mo:core/Iter";
import Nat "mo:core/Nat";
import Nat32 "mo:core/Nat32";
import Order "mo:core/Order";
import Prim "mo:⛔";
import Runtime "mo:core/Runtime";
import VarArray "mo:core/VarArray";

module {
  /// A red-black tree node: `?(left, word, right)`. The word packs the node's
  /// *index* into the key array with its color, `word = index << 1 | red`,
  /// where `red` is 1 for a red node and 0 for a black one. The index is not a
  /// key: comparisons during tree operations dereference the array. `null` is
  /// the empty tree (also used for leaves). Packing the color into the index
  /// makes a node a single tuple of three fields. The index has 31 bits, so an
  /// enumeration holds at most `2 ** 31` keys.
  public type Tree = ?(Tree, Nat32, Tree);

  // The index stored in a node's word.
  func indexOf(w : Nat32) : Nat = Prim.nat32ToNat(w >> 1);

  // The word of a new (red) node for `index`. The index is below the array's
  // capacity, at most 2 ** 31 (see `next_size`), so it fits into the 31 bits
  // next to the color. Inserting into a full enumeration of 2 ** 31 keys
  // computes a wrong word here, but then traps in `next_size`, which reverts
  // the whole message.
  func redWord(index : Nat) : Nat32 = Prim.intToNat32Wrap(index) << 1 | 1;

  // ── Red-black tree / array-growth helpers shared by both modules ──

  // Rebalances a subtree after an insertion into its left child
  // (standard Okasaki red-black tree balancing). `yb` is the (black) word of
  // the node being rebuilt; `w ^ 1` turns a red word black.
  func lbalance(left : Tree, yb : Nat32, right : Tree) : Tree {
    switch left {
      case (?(ll, lw, lr)) {
        if (lw & 1 == 1) {
          switch ll {
            case (?(l1, w1, r1)) if (w1 & 1 == 1) return ?(?(l1, w1 ^ 1, r1), lw, ?(lr, yb, right));
            case null {};
          };
          switch lr {
            case (?(l2, w2, r2)) if (w2 & 1 == 1) return ?(?(ll, lw ^ 1, l2), w2, ?(r2, yb, right));
            case null {};
          };
        };
      };
      case null {};
    };
    ?(left, yb, right);
  };

  // Rebalances a subtree after an insertion into its right child (mirror of `lbalance`).
  func rbalance(left : Tree, yb : Nat32, right : Tree) : Tree {
    switch right {
      case (?(rl, rw, rr)) {
        if (rw & 1 == 1) {
          switch rr {
            case (?(l2, w2, r2)) if (w2 & 1 == 1) return ?(?(left, yb, rl), rw, ?(l2, w2 ^ 1, r2));
            case null {};
          };
          switch rl {
            case (?(l1, w1, r1)) if (w1 & 1 == 1) return ?(?(left, yb, l1), w1, ?(r1, rw ^ 1, rr));
            case null {};
          };
        };
      };
      case null {};
    };
    ?(left, yb, right);
  };

  // The tree after an insertion, with its root made black.
  func blackRoot(t : Tree) : Tree = switch t {
    case (?(l, w, r)) if (w & 1 == 1) ?(l, w ^ 1, r) else t;
    case null t;
  };

  // The tree after inserting `key`, and its index: its existing index if it
  // is present, otherwise `size`, the index of a new node. If `key` is
  // present, the tree is returned unchanged.
  func ins<K>(tree : Tree, compare : (K, K) -> Order.Order, array : [var K], key : K, size : Nat) : (Tree, Nat) {
    switch tree {
      case (?(left, w, right)) {
        let y = indexOf(w);
        switch (compare(key, array[y])) {
          case (#less) {
            let (newLeft, index) = ins(left, compare, array, key, size);
            if (index != size) return (tree, index); // key present: subtree unchanged
            (if (w & 1 == 0) lbalance(newLeft, w, right) else ?(newLeft, w, right), index);
          };
          case (#greater) {
            let (newRight, index) = ins(right, compare, array, key, size);
            if (index != size) return (tree, index); // key present: subtree unchanged
            (if (w & 1 == 0) rbalance(left, w, newRight) else ?(left, w, newRight), index);
          };
          case (#equal) (tree, y);
        };
      };
      case null (?(null, redWord(size), null), size);
    };
  };

  // `ins` for `Blob` keys, comparing with `Prim.blobCompare`.
  func insBlob(tree : Tree, array : [var Blob], key : Blob, size : Nat) : (Tree, Nat) {
    switch tree {
      case (?(left, w, right)) {
        let y = indexOf(w);
        let res = Prim.blobCompare(key, array[y]);
        if (res < 0) {
          let (newLeft, index) = insBlob(left, array, key, size);
          if (index != size) return (tree, index); // key present: subtree unchanged
          (if (w & 1 == 0) lbalance(newLeft, w, right) else ?(newLeft, w, right), index);
        } else if (res > 0) {
          let (newRight, index) = insBlob(right, array, key, size);
          if (index != size) return (tree, index); // key present: subtree unchanged
          (if (w & 1 == 0) rbalance(left, w, newRight) else ?(left, w, newRight), index);
        } else {
          (tree, y);
        };
      };
      case null (?(null, redWord(size), null), size);
    };
  };

  // Returns the next array capacity when the array of `n_` slots is full,
  // growing by a factor of roughly sqrt(2) and rounding to a multiple of a
  // power of two: 0, 1, 2, 3, 4, 6, 8, 12, ..., 3 * 2 ** 29, 2 ** 31.
  // `n_ == 0` is the array of an empty enumeration, which has no slots.
  // Traps when the array already has 2 ** 31 slots: an enumeration holds at
  // most 2 ** 31 keys, so that a key's index fits into the 31 bits of a node's
  // word next to the color.
  func next_size(n_ : Nat) : Nat {
    if (n_ <= 1) return n_ + 1;
    let n = Prim.intToNat32Wrap(n_); // no wrap: the capacity is at most 2 ** 31
    if (n & 0x8000_0000 != 0) Runtime.trap("Enumeration is full (2 ** 31 keys)");
    let s = 30 - Nat32.bitcountLeadingZero(n); // n >= 2, so s >= 0
    (((n >> s) +% 1) << s).toNat();
  };

  /// Bidirectional enumeration of keys of type `K` in the order they are added.
  /// The map from `K` to index `Nat` is implemented as a red-black tree;
  /// the map from index `Nat` to `K` is implemented as an array.
  ///
  /// The functions that compare keys (`insert`, `add`, `lookup`, `containsKey`)
  /// take the comparison as an implicit argument `compare`. It is resolved from
  /// the key type, so the key type's module must be imported, e.g.
  /// `import Text "mo:core/Text"` for `Text` keys. The examples below assume
  /// that import.
  ///
  /// Example:
  /// ```motoko
  /// let e = Enumeration.empty<Text>();
  /// ```
  public module Enumeration {
    /// The enumeration state. It consists only of stable types, so a value can
    /// be stored directly in a `stable` variable. The fields are an
    /// implementation detail; operate on it through the functions below.
    public type Enumeration<K> = {
      var array : [var K];
      var size_ : Nat;
      var tree : Tree;
    };

    /// Creates a new, empty enumeration.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// ```
    /// Runtime: O(1)
    public func empty<K>() : Enumeration<K> {
      {
        var array = [var] : [var K];
        var size_ = 0;
        var tree = (null : Tree);
      };
    };

    /// Add `key` to the enumeration and return `(isNew, index)`, where `isNew`
    /// is `true` if the key was not present before (and has now been appended
    /// at a new `index`), or `false` if it was already present (and `index` is
    /// its existing index). The key is never stored twice.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.insert("abc") == (true, 0));
    /// assert(e.insert("aaa") == (true, 1));
    /// assert(e.insert("abc") == (false, 0));
    /// ```
    /// Traps if the enumeration already holds the maximum of `2 ** 31` keys
    /// and `key` is new.
    ///
    /// Runtime: O(log(n)) amortized; O(n) when the key array has to grow.
    public func insert<K>(self : Enumeration<K>, compare : (implicit : (K, K) -> Order.Order), key : K) : (Bool, Nat) {
      let array = self.array;
      let size = self.size_;

      let (tree, index) = ins(self.tree, compare, array, key, size);
      if (index != size) return (false, index);
      self.tree := blackRoot(tree);

      if (size == array.size()) {
        // Reserve slots need to hold some valid `K`; they are never read
        // (`at`/`get` are bounds-checked against `size_`). We reuse the first
        // stored key `array[0]`, except on the very first insertion when no
        // element exists yet, where we use `key` itself.
        let filler = if (size == 0) key else array[0];
        self.array := VarArray.tabulate<K>(next_size(size), func(i) = if (i < size) { array[i] } else { filler });
      };
      self.array[index] := key;
      self.size_ += 1;

      (true, index);
    };

    /// Add `key` to the enumeration and return its index: a new index (equal to
    /// the previous `size`) if the key is new, or its existing index if it was
    /// already present. Use `insert` if you also need to know whether the key was new.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.add("abc") == 0);
    /// ```
    /// Traps if the enumeration already holds the maximum of `2 ** 31` keys
    /// and `key` is new.
    ///
    /// Runtime: O(log(n)) amortized; O(n) when the key array has to grow.
    public func add<K>(self : Enumeration<K>, compare : (implicit : (K, K) -> Order.Order), key : K) : Nat = insert(self, compare, key).1;

    /// Returns `?index`, where `index` is the position of `key` in the order it was added, or `null` if `key` is not present.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.lookup("abc") == ?0);
    /// assert(e.lookup("aaa") == ?1);
    /// assert(e.lookup("bbb") == null);
    /// ```
    /// Runtime: O(log(n))
    public func lookup<K>(self : Enumeration<K>, compare : (implicit : (K, K) -> Order.Order), key : K) : ?Nat {
      let array = self.array;
      var t = self.tree;
      loop {
        switch t {
          case (?(l, w, r)) {
            let y = indexOf(w);
            switch (compare(key, array[y])) {
              case (#less) t := l;
              case (#equal) return ?y;
              case (#greater) t := r;
            };
          };
          case (null) return null;
        };
      };
    };

    /// Returns `true` if `key` is present in the enumeration, `false` otherwise.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.containsKey("abc"));
    /// assert(not e.containsKey("bbb"));
    /// ```
    /// Runtime: O(log(n))
    public func containsKey<K>(self : Enumeration<K>, compare : (implicit : (K, K) -> Order.Order), key : K) : Bool {
      switch (lookup(self, compare, key)) {
        case (?_) true;
        case null false;
      };
    };

    /// Returns the key at index `index`.
    /// Traps if `index >= size`.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.at(0) == "abc");
    /// assert(e.at(1) == "aaa");
    /// ```
    /// Runtime: O(1)
    public func at<K>(self : Enumeration<K>, index : Nat) : K {
      if (index < self.size_) { self.array[index] } else {
        Runtime.trap("Index out of bounds");
      };
    };

    /// Returns the key at index `index` as an option, or `null` when `index >= size`.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.get(0) == ?"abc");
    /// assert(e.get(1) == ?"aaa");
    /// assert(e.get(2) == null);
    /// ```
    /// Runtime: O(1)
    public func get<K>(self : Enumeration<K>, index : Nat) : ?K {
      if (index < self.size_) { ?self.array[index] } else {
        null;
      };
    };

    /// Returns the number of keys in the enumeration.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.size() == 2);
    /// ```
    /// Runtime: O(1)
    public func size<K>(self : Enumeration<K>) : Nat = self.size_;

    /// Returns `true` if the enumeration is empty, `false` otherwise.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.isEmpty());
    /// assert(e.add("abc") == 0);
    /// assert(not e.isEmpty());
    /// ```
    /// Runtime: O(1)
    public func isEmpty<K>(self : Enumeration<K>) : Bool = self.size_ == 0;

    /// Returns the keys in index range `[left, right)` as a lazy iterator,
    /// in the order they were added. Traps if `right > size` or `left > right`.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.add("bbb") == 2);
    /// assert(Iter.toArray(e.range(1, 3)) == ["aaa", "bbb"]);
    /// ```
    /// Runtime: O(1) per `next` call.
    public func range<K>(self : Enumeration<K>, left : Nat, right : Nat) : Iter.Iter<K> {
      assert left <= right and right <= self.size_;
      let array = self.array;
      var i = left;
      {
        next = func() : ?K {
          if (i >= right) return null;
          let x = array[i];
          i += 1;
          ?x;
        };
      };
    };

    /// Returns the keys in index range `[left, right)` as an array, in the
    /// order they were added. Traps if `right > size` or `left > right`.
    ///
    /// Example:
    /// ```motoko
    /// let e = Enumeration.empty<Text>();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.add("bbb") == 2);
    /// assert(e.sliceToArray(0, 2) == ["abc", "aaa"]);
    /// ```
    /// Runtime: O(right - left)
    public func sliceToArray<K>(self : Enumeration<K>, left : Nat, right : Nat) : [K] {
      assert left <= right and right <= self.size_;
      let array = self.array;
      Array.tabulate<K>(right - left, func(i) = array[left + i]);
    };
  };

  /// A performance-optimized version of `Enumeration<Blob>`.
  ///
  /// It is functionally equivalent to `Enumeration.empty<Blob>()` used with
  /// `Blob.compare`, but faster: the red-black tree compares with the primitive
  /// `Prim.blobCompare` directly, without calling a `compare` function and
  /// converting the result to an `Order`. Prefer this module whenever the keys
  /// are `Blob`s.
  public module BlobEnumeration {
    /// The enumeration state. It consists only of stable types, so a value can
    /// be stored directly in a `stable` variable. The fields are an
    /// implementation detail; operate on it through the functions below.
    public type BlobEnumeration = {
      var array : [var Blob];
      var size_ : Nat;
      var tree : Tree;
    };

    /// Creates a new, empty enumeration.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// ```
    /// Runtime: O(1)
    public func empty() : BlobEnumeration {
      {
        // no slots, like `Enumeration.empty<Blob>()`; the first insertion
        // allocates the array. Values created by earlier versions have
        // one empty reserve slot instead; `insert` accepts both.
        var array = [var] : [var Blob];
        var size_ = 0;
        var tree = (null : Tree);
      };
    };

    /// Add `key` to the enumeration and return `(isNew, index)`, where `isNew`
    /// is `true` if the key was not present before (and has now been appended
    /// at a new `index`), or `false` if it was already present (and `index` is
    /// its existing index). The key is never stored twice.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.insert("abc") == (true, 0));
    /// assert(e.insert("aaa") == (true, 1));
    /// assert(e.insert("abc") == (false, 0));
    /// ```
    /// Traps if the enumeration already holds the maximum of `2 ** 31` keys
    /// and `key` is new.
    ///
    /// Runtime: O(log(n)) amortized; O(n) when the key array has to grow.
    public func insert(self : BlobEnumeration, key : Blob) : (Bool, Nat) {
      let array = self.array;
      let size = self.size_;

      let (tree, index) = insBlob(self.tree, array, key, size);
      if (index != size) return (false, index);
      self.tree := blackRoot(tree);

      if (size == array.size()) {
        self.array := VarArray.tabulate<Blob>(next_size(size), func(i) = if (i < size) { array[i] } else { "" });
      };
      self.array[index] := key;
      self.size_ += 1;

      (true, index);
    };

    /// Add `key` to the enumeration and return its index: a new index (equal to
    /// the previous `size`) if the key is new, or its existing index if it was
    /// already present. Use `insert` if you also need to know whether the key was new.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.add("abc") == 0);
    /// ```
    /// Traps if the enumeration already holds the maximum of `2 ** 31` keys
    /// and `key` is new.
    ///
    /// Runtime: O(log(n)) amortized; O(n) when the key array has to grow.
    public func add(self : BlobEnumeration, key : Blob) : Nat = insert(self, key).1;

    /// Returns `?index`, where `index` is the position of `key` in the order it was added, or `null` if `key` is not present.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.lookup("abc") == ?0);
    /// assert(e.lookup("aaa") == ?1);
    /// assert(e.lookup("bbb") == null);
    /// ```
    /// Runtime: O(log(n))
    public func lookup(self : BlobEnumeration, key : Blob) : ?Nat {
      let array = self.array;
      var t = self.tree;
      loop {
        switch t {
          case (?(l, w, r)) {
            let y = indexOf(w);
            let res = Prim.blobCompare(key, array[y]);
            if (res < 0) {
              t := l;
            } else if (res > 0) {
              t := r;
            } else {
              return ?y;
            };
          };
          case (null) return null;
        };
      };
    };

    /// Returns `true` if `key` is present in the enumeration, `false` otherwise.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.containsKey("abc"));
    /// assert(not e.containsKey("bbb"));
    /// ```
    /// Runtime: O(log(n))
    public func containsKey(self : BlobEnumeration, key : Blob) : Bool {
      switch (lookup(self, key)) {
        case (?_) true;
        case null false;
      };
    };

    /// Returns the key at index `index`.
    /// Traps if `index >= size`.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.at(0) == "abc");
    /// assert(e.at(1) == "aaa");
    /// ```
    /// Runtime: O(1)
    public func at(self : BlobEnumeration, index : Nat) : Blob {
      if (index < self.size_) { self.array[index] } else {
        Runtime.trap("Index out of bounds");
      };
    };

    /// Returns the key at index `index` as an option, or `null` when `index >= size`.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.get(0) == ?"abc");
    /// assert(e.get(1) == ?"aaa");
    /// assert(e.get(2) == null);
    /// ```
    /// Runtime: O(1)
    public func get(self : BlobEnumeration, index : Nat) : ?Blob {
      if (index < self.size_) { ?self.array[index] } else {
        null;
      };
    };

    /// Returns the number of keys in the enumeration.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.size() == 2);
    /// ```
    /// Runtime: O(1)
    public func size(self : BlobEnumeration) : Nat = self.size_;

    /// Returns `true` if the enumeration is empty, `false` otherwise.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.isEmpty());
    /// assert(e.add("abc") == 0);
    /// assert(not e.isEmpty());
    /// ```
    /// Runtime: O(1)
    public func isEmpty(self : BlobEnumeration) : Bool = self.size_ == 0;

    /// Returns the keys in index range `[left, right)` as a lazy iterator,
    /// in the order they were added. Traps if `right > size` or `left > right`.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.add("bbb") == 2);
    /// assert(Iter.toArray(e.range(1, 3)) == ["aaa", "bbb"]);
    /// ```
    /// Runtime: O(1) per `next` call.
    public func range(self : BlobEnumeration, left : Nat, right : Nat) : Iter.Iter<Blob> {
      assert left <= right and right <= self.size_;
      let array = self.array;
      var i = left;
      {
        next = func() : ?Blob {
          if (i >= right) return null;
          let x = array[i];
          i += 1;
          ?x;
        };
      };
    };

    /// Returns the keys in index range `[left, right)` as an array, in the
    /// order they were added. Traps if `right > size` or `left > right`.
    ///
    /// Example:
    /// ```motoko
    /// let e = BlobEnumeration.empty();
    /// assert(e.add("abc") == 0);
    /// assert(e.add("aaa") == 1);
    /// assert(e.add("bbb") == 2);
    /// assert(e.sliceToArray(0, 2) == ["abc", "aaa"]);
    /// ```
    /// Runtime: O(right - left)
    public func sliceToArray(self : BlobEnumeration, left : Nat, right : Nat) : [Blob] {
      assert left <= right and right <= self.size_;
      let array = self.array;
      Array.tabulate<Blob>(right - left, func(i) = array[left + i]);
    };
  };
};
