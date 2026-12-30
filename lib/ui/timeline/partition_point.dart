/// How many of the first [length] indexes pass [test], when all that pass come
/// before all that fail.
int partitionPoint(int length, bool Function(int index) test) {
  var low = 0;
  var high = length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (test(middle)) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}
