/// Current-season training book. It can raise a skill directly from any rank
/// between 0 and 8 to rank 9, but cannot raise skills beyond rank 11.
const trainingBookName = '百战招式要诀通本·详解';
const trainingBookTargetRank = 11;

/// Remaining books needed to reach the book's own rank cap.
int trainingBookCost(int rank) {
  if (rank < 9) return 1 + 2 + 5;
  if (rank == 9) return 2 + 5;
  if (rank == 10) return 5;
  return 0;
}

int totalTrainingBooks(Iterable<int> ranks) =>
    ranks.fold(0, (total, rank) => total + trainingBookCost(rank));
