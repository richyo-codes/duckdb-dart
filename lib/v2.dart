/// Experimental native DuckDB C API v2. Requires the bundled DuckDB 2.0.1.
@experimental
library;

import 'package:meta/meta.dart' show experimental;

export 'src/api/exception.dart';
export 'src/v2/session.dart'
    show DuckDBV2, DuckDBV2Exception, DuckDBV2Statement;
