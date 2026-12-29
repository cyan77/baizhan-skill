import 'package:baizhan_skill/training_book.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  print('PASS: $label');
}

void main() {
  for (var rank = 0; rank <= 8; rank++) {
    check(trainingBookCost(rank) == 8, 'rank $rank needs 8 books');
  }
  check(trainingBookCost(9) == 7, 'rank 9 needs 7 books');
  check(trainingBookCost(10) == 5, 'rank 10 needs 5 books');
  for (var rank = 11; rank <= 15; rank++) {
    check(trainingBookCost(rank) == 0, 'rank $rank needs no books');
  }
  check(totalTrainingBooks([0, 8, 9, 10, 11, 12]) == 28, 'mixed-rank total');
  check(totalTrainingBooks([]) == 0, 'empty skills');
  check(totalTrainingBooks([11, 12, 13]) == 0, 'all skills complete');
}
