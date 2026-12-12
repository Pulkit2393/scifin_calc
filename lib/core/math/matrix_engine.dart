import 'angle_unit.dart';

/// Maximum matrix dimension under the Rule of 9 (1..9 per side).
const int kMatrixMaxDimension = 9;

/// Dense real matrix with 1–9 rows/columns (CALC_PRO_SPEC.md §3.5).
class Matrix {
  Matrix.fromRows(List<List<double>> rows)
      : rows = rows.length,
        cols = rows.isEmpty ? 0 : rows.first.length,
        data = [
          for (final r in rows) List<double>.from(r),
        ] {
    if (this.rows < 1 ||
        this.rows > kMatrixMaxDimension ||
        cols < 1 ||
        cols > kMatrixMaxDimension) {
      throw ArgumentError('Matrix dimensions must be within 1×1 … 9×9');
    }
    for (final r in data) {
      if (r.length != cols) {
        throw ArgumentError('All matrix rows must have the same length');
      }
    }
  }

  Matrix.zeros(this.rows, this.cols)
      : data = List.generate(rows, (_) => List<double>.filled(cols, 0)) {
    if (rows < 1 ||
        rows > kMatrixMaxDimension ||
        cols < 1 ||
        cols > kMatrixMaxDimension) {
      throw ArgumentError('Matrix dimensions must be within 1×1 … 9×9');
    }
  }

  factory Matrix.identity(int n) {
    final m = Matrix.zeros(n, n);
    for (var i = 0; i < n; i++) {
      m.data[i][i] = 1;
    }
    return m;
  }

  final int rows;
  final int cols;
  final List<List<double>> data;

  double at(int i, int j) => data[i][j];

  Matrix copy() => Matrix.fromRows(data);

  void _requireSameDims(Matrix other, String op) {
    if (rows != other.rows || cols != other.cols) {
      throw MathDomainException(
          'Dimension Error: $op requires identical dimensions');
    }
  }

  Matrix add(Matrix other) {
    _requireSameDims(other, 'add');
    return Matrix.fromRows([
      for (var i = 0; i < rows; i++)
        [for (var j = 0; j < cols; j++) data[i][j] + other.data[i][j]],
    ]);
  }

  Matrix sub(Matrix other) {
    _requireSameDims(other, 'sub');
    return Matrix.fromRows([
      for (var i = 0; i < rows; i++)
        [for (var j = 0; j < cols; j++) data[i][j] - other.data[i][j]],
    ]);
  }

  Matrix mul(Matrix other) {
    if (cols != other.rows) {
      throw const MathDomainException(
          'Dimension Error: mul requires cols(A) == rows(B)');
    }
    return Matrix.fromRows([
      for (var i = 0; i < rows; i++)
        [
          for (var j = 0; j < other.cols; j++)
            List.generate(cols, (k) => data[i][k] * other.data[k][j])
                .fold<double>(0, (a, b) => a + b),
        ],
    ]);
  }

  Matrix transpose() => Matrix.fromRows([
        for (var j = 0; j < cols; j++)
          [for (var i = 0; i < rows; i++) data[i][j]],
      ]);

  Matrix scale(double factor) => Matrix.fromRows([
        for (final row in data) [for (final v in row) v * factor],
      ]);

  /// Determinant via LU decomposition with partial pivoting (§3.5).
  double determinant() {
    if (rows != cols) {
      throw const MathDomainException(
          'Dimension Error: det requires a square matrix');
    }
    final a = copy();
    var det = 1.0;
    for (var col = 0; col < rows; col++) {
      final pivot = _partialPivot(a, col);
      if (a.data[pivot][col].abs() < 1e-300) return 0;
      if (pivot != col) {
        final tmp = a.data[pivot];
        a.data[pivot] = a.data[col];
        a.data[col] = tmp;
        det = -det;
      }
      det *= a.data[col][col];
      for (var r = col + 1; r < rows; r++) {
        final factor = a.data[r][col] / a.data[col][col];
        for (var c = col; c < cols; c++) {
          a.data[r][c] -= factor * a.data[col][c];
        }
      }
    }
    return det;
  }

  /// Inverse via Gauss–Jordan elimination with partial pivoting.
  /// Throws `Singular / Ill-conditioned Matrix Error` when |det| ≤ 1e-12
  /// or any partial pivot drops below 1e-12 in magnitude (§3.5, Rule of 9).
  Matrix inverse() {
    if (rows != cols) {
      throw const MathDomainException(
          'Dimension Error: inverse requires a square matrix');
    }
    if (determinant().abs() <= 1e-12) {
      throw const MathDomainException(
          'Singular / Ill-conditioned Matrix Error');
    }
    final n = rows;
    final aug = [
      for (var i = 0; i < n; i++)
        [
          ...data[i],
          for (var j = 0; j < n; j++) i == j ? 1.0 : 0.0,
        ],
    ];
    for (var col = 0; col < n; col++) {
      var pivot = col;
      var best = aug[col][col].abs();
      for (var r = col + 1; r < n; r++) {
        if (aug[r][col].abs() > best) {
          best = aug[r][col].abs();
          pivot = r;
        }
      }
      if (best < 1e-12) {
        throw const MathDomainException(
            'Singular / Ill-conditioned Matrix Error');
      }
      if (pivot != col) {
        final tmp = aug[pivot];
        aug[pivot] = aug[col];
        aug[col] = tmp;
      }
      final div = aug[col][col];
      for (var c = 0; c < 2 * n; c++) {
        aug[col][c] /= div;
      }
      for (var r = 0; r < n; r++) {
        if (r == col) continue;
        final factor = aug[r][col];
        if (factor == 0) continue;
        for (var c = 0; c < 2 * n; c++) {
          aug[r][c] -= factor * aug[col][c];
        }
      }
    }
    return Matrix.fromRows([
      for (var i = 0; i < n; i++) aug[i].sublist(n),
    ]);
  }

  /// Reduced row echelon form (Gauss–Jordan with partial pivoting).
  Matrix rref() {
    final a = [
      for (final row in data) List<double>.from(row),
    ];
    var pivotRow = 0;
    for (var col = 0; col < cols && pivotRow < rows; col++) {
      var pivot = pivotRow;
      var best = a[pivotRow][col].abs();
      for (var r = pivotRow + 1; r < rows; r++) {
        if (a[r][col].abs() > best) {
          best = a[r][col].abs();
          pivot = r;
        }
      }
      if (best < 1e-10) continue;
      if (pivot != pivotRow) {
        final tmp = a[pivot];
        a[pivot] = a[pivotRow];
        a[pivotRow] = tmp;
      }
      final div = a[pivotRow][col];
      for (var c = 0; c < cols; c++) {
        a[pivotRow][c] /= div;
      }
      for (var r = 0; r < rows; r++) {
        if (r == pivotRow) continue;
        final factor = a[r][col];
        if (factor == 0) continue;
        for (var c = 0; c < cols; c++) {
          a[r][c] -= factor * a[pivotRow][c];
        }
      }
      pivotRow++;
    }
    return Matrix.fromRows(a);
  }

  int get rank {
    final r = rref();
    var count = 0;
    for (var i = 0; i < rows; i++) {
      if (r.data[i].any((v) => v.abs() > 1e-10)) count++;
    }
    return count;
  }

  double get trace {
    if (rows != cols) return 0;
    var sum = 0.0;
    for (var i = 0; i < rows; i++) {
      sum += data[i][i];
    }
    return sum;
  }

  static int _partialPivot(Matrix a, int col) {
    var pivot = col;
    var best = a.data[col][col].abs();
    for (var r = col + 1; r < a.rows; r++) {
      final v = a.data[r][col].abs();
      if (v > best) {
        best = v;
        pivot = r;
      }
    }
    return pivot;
  }

  @override
  bool operator ==(Object other) {
    if (other is! Matrix || rows != other.rows || cols != other.cols) {
      return false;
    }
    for (var i = 0; i < rows; i++) {
      for (var j = 0; j < cols; j++) {
        if ((data[i][j] - other.data[i][j]).abs() > 1e-9) return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(rows, cols);

  @override
  String toString() =>
      data.map((r) => '[${r.map(_fmt).join(', ')}]').join('\n');

  static String _fmt(double v) {
    if (v == v.truncateToDouble() && v.abs() < 1e15) {
      return v.toInt().toString();
    }
    return v.toStringAsFixed(6);
  }
}
