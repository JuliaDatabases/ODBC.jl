# whether a julia value needs wrapped in an array in order to call pointer(value)
# needswrapped(x::API.SQLSMALLINT) = x != API.SQL_C_CHAR && x != API.SQL_C_WCHAR && x != API.SQL_C_BINARY
needswrapped(x::Union{AbstractString, Vector{UInt8}}) = false
needswrapped(x::DecFP.DecimalFloatingPoint) = false
needswrapped(x) = true
const MISSING_BUF = [missing]

# convert a julia value to the "C type" storage the driver expects
ccast(x) = x
ccast(x::AbstractString) = String(x)
ccast(x::Date) = API.SQLDate(x)
ccast(x::DateTime) = API.SQLTimestamp(x)
ccast(x::Time) = API.SQLTime(x)
ccast(x::DecFP.DecimalFloatingPoint) = string(x)
ccast(x::UUID) = API.SQLGUID(x)

_zero(T) = zero(T)

function newarray(T, nullable, rows)
    if nullable == API.SQL_NO_NULLS
        return Vector{T}(undef, rows)
    else
        A = Vector{Union{Missing, T}}(undef, rows)
        fill!(A, _zero(T))
        return A
    end
end

@inline function specialize(f, @nospecialize(x))
    if x isa Vector{Missing}
        return f(x)
    elseif x isa String
        return f(x)
    elseif x isa Vector{UInt8}
        return f(x)
    elseif x isa Vector{Float32}
        return f(x)
    elseif x isa Vector{Float64}
        return f(x)
    elseif x isa Vector{Int8}
        return f(x)
    elseif x isa Vector{Int16}
        return f(x)
    elseif x isa Vector{Int32}
        return f(x)
    elseif x isa Vector{Int64}
        return f(x)
    elseif x isa Vector{Bool}
        return f(x)
    elseif x isa Vector{UInt16}
        return f(x)
    elseif x isa Vector{UInt32}
        return f(x)
    elseif x isa Vector{UInt64}
        return f(x)
    elseif x isa Vector{API.SQLDate}
        return f(x)
    elseif x isa Vector{API.SQLTimestamp}
        return f(x)
    elseif x isa Vector{API.SQLTime}
        return f(x)
    elseif x isa Vector{API.SQLGUID}
        return f(x)
    elseif x isa Vector{Union{Missing, Float32}}
        return f(x)
    elseif x isa Vector{Union{Missing, Float64}}
        return f(x)
    elseif x isa Vector{Union{Missing, Int8}}
        return f(x)
    elseif x isa Vector{Union{Missing, Int16}}
        return f(x)
    elseif x isa Vector{Union{Missing, Int32}}
        return f(x)
    elseif x isa Vector{Union{Missing, Int64}}
        return f(x)
    elseif x isa Vector{Union{Missing, Bool}}
        return f(x)
    elseif x isa Vector{Union{Missing, API.SQLDate}}
        return f(x)
    elseif x isa Vector{Union{Missing, API.SQLTimestamp}}
        return f(x)
    elseif x isa Vector{Union{Missing, API.SQLTime}}
        return f(x)
    elseif x isa Vector{Union{Missing, API.SQLGUID}}
        return f(x)
    elseif x isa Vector{Union{Missing, UInt8}}
        return f(x)
    elseif x isa Vector{Union{Missing, UInt16}}
        return f(x)
    elseif x isa Vector{Union{Missing, UInt32}}
        return f(x)
    elseif x isa Vector{Union{Missing, UInt64}}
        return f(x)
    end
end

mutable struct Buffer
    buffer::Union{
        Vector{Missing},
        String,
        Vector{UInt8},
        Vector{Float32},
        Vector{Float64},
        Vector{Int8},
        Vector{Int16},
        Vector{Int32},
        Vector{Int64},
        Vector{Bool},
        Vector{UInt16},
        Vector{UInt32},
        Vector{UInt64},
        Vector{API.SQLDate},
        Vector{API.SQLTimestamp},
        Vector{API.SQLTime},
        Vector{API.SQLGUID},
        Vector{Union{Missing, Float32}},
        Vector{Union{Missing, Float64}},
        Vector{Union{Missing, Int8}},
        Vector{Union{Missing, Int16}},
        Vector{Union{Missing, Int32}},
        Vector{Union{Missing, Int64}},
        Vector{Union{Missing, Bool}},
        Vector{Union{Missing, API.SQLDate}},
        Vector{Union{Missing, API.SQLTimestamp}},
        Vector{Union{Missing, API.SQLTime}},
        Vector{Union{Missing, API.SQLGUID}},
        Vector{Union{Missing, UInt8}},
        Vector{Union{Missing, UInt16}},
        Vector{Union{Missing, UInt32}},
        Vector{Union{Missing, UInt64}},
    }

    # for parameter binding
    function Buffer(x)
        y = ccast(x)
        return new(needswrapped(x) ? Union{Missing, typeof(y)}[y] : y)
    end

    # for data fetching
    function Buffer(ctype::API.SQLSMALLINT, columnsize, rows, nullable)
        if ctype == API.SQL_C_DOUBLE
            return new(newarray(Float64, nullable, rows))
        elseif ctype == API.SQL_C_FLOAT
            return new(newarray(Float32, nullable, rows))
        elseif ctype == API.SQL_C_STINYINT
            return new(newarray(Int8, nullable, rows))
        elseif ctype == API.SQL_C_SSHORT
            return new(newarray(Int16, nullable, rows))
        elseif ctype == API.SQL_C_SLONG
            return new(newarray(Int32, nullable, rows))
        elseif ctype == API.SQL_C_SBIGINT
            return new(newarray(Int64, nullable, rows))
        elseif ctype == API.SQL_C_UTINYINT
            return new(newarray(UInt8, nullable, rows))
        elseif ctype == API.SQL_C_USHORT
            return new(newarray(UInt16, nullable, rows))
        elseif ctype == API.SQL_C_ULONG
            return new(newarray(UInt32, nullable, rows))
        elseif ctype == API.SQL_C_UBIGINT
            return new(newarray(UInt64, nullable, rows))
        elseif ctype == API.SQL_C_BIT
            return new(newarray(Bool, nullable, rows))
        elseif ctype == API.SQL_C_TYPE_DATE
            return new(newarray(API.SQLDate, nullable, rows))
        elseif ctype == API.SQL_C_TYPE_TIMESTAMP
            return new(newarray(API.SQLTimestamp, nullable, rows))
        elseif ctype == API.SQL_C_TYPE_TIME
            return new(newarray(API.SQLTime, nullable, rows))
        elseif ctype == API.SQL_C_GUID
            return new(newarray(API.SQLGUID, nullable, rows))
        else
            return new(Vector{UInt8}(undef, columnsize * rows))
        end
    end

end

Base.pointer(b::Buffer) = specialize(pointer, b.buffer)
Base.pointer(b::Buffer, i) = specialize(x -> pointer(x, i), b.buffer)

function update!(b::Buffer, @nospecialize(x))
    if x === missing
        b.buffer = MISSING_BUF
    else
        y = ccast(x)
        if needswrapped(x)
            specialize(b.buffer) do buf
                if y isa eltype(buf)
                    buf[1] = y
                else
                    b.buffer = Union{Missing, typeof(y)}[y]
                end
            end
        else
            b.buffer = y
        end
    end
    return
end

# NOTE: this bufferlength only applies to parameter binding for strings/bytes
bufferlength(b::Buffer) = specialize(sizeof, b.buffer)

# https://docs.microsoft.com/en-us/sql/odbc/reference/appendixes/column-size?view=sql-server-ver15
columnsize(x) = 0
columnsize(x::Union{String, Vector{UInt8}}) = sizeof(x)
columnsize(x::Vector{T}) where {T <: Union{Float32, Float64}} = ndigits(trunc(Int, maxintfloat(T))) - 1
columnsize(x::Vector{Bool}) = 1
columnsize(x::Vector{T}) where {T <: Integer} = ndigits(typemax(T))
columnsize(x::Vector{API.SQLDate}) = 10
columnsize(x::Vector{API.SQLTime}) = 9
# a DateTime parameter, "yyyy-mm-dd hh:mm:ss.fff", carries milliseconds; SQL Server rejects fractional seconds
# beyond DecimalDigits. Parameter buffers are Vector{Union{Missing, T}}.
columnsize(x::Vector{Union{Missing, API.SQLTimestamp}}) = 23
columnsize(b::Buffer) = specialize(columnsize, b.buffer)

# https://docs.microsoft.com/en-us/sql/odbc/reference/appendixes/decimal-digits?view=sql-server-ver15
decimaldigits(x) = 0
decimaldigits(x::Vector{Union{Missing, API.SQLTimestamp}}) = 3
decimaldigits(b::Buffer) = specialize(decimaldigits, b.buffer)

# returns (C type, SQL type) given an input julia value
# so: for a julia value, what should the C buffer be for binding the variable
# and what is the SQL type the driver should expect
# An unsigned integer is declared as the next wider SQL type, which holds all its values: drivers that convert
# parameters to their SQL type (psqlODBC) reject 65535 declared as SQL_SMALLINT. UInt64 has no wider integer type.
bindtypes(x) = API.SQL_C_CHAR, API.SQL_VARCHAR
bindtypes(x::Int16) = API.SQL_C_SSHORT, API.SQL_SMALLINT
bindtypes(x::UInt16) = API.SQL_C_USHORT, API.SQL_INTEGER
bindtypes(x::Int32) = API.SQL_C_SLONG, API.SQL_INTEGER
bindtypes(x::UInt32) = API.SQL_C_ULONG, API.SQL_BIGINT
bindtypes(x::Float32) = API.SQL_C_FLOAT, API.SQL_REAL
bindtypes(x::Float64) = API.SQL_C_DOUBLE, API.SQL_DOUBLE
bindtypes(x::Bool) = API.SQL_C_BIT, API.SQL_BIT
bindtypes(x::Int8) = API.SQL_C_STINYINT, API.SQL_TINYINT
bindtypes(x::UInt8) = API.SQL_C_UTINYINT, API.SQL_SMALLINT
bindtypes(x::Int64) = API.SQL_C_SBIGINT, API.SQL_BIGINT
bindtypes(x::UInt64) = API.SQL_C_UBIGINT, API.SQL_BIGINT
bindtypes(x::Vector{UInt8}) = API.SQL_C_BINARY, API.SQL_VARBINARY
bindtypes(x::Date) = API.SQL_C_TYPE_DATE, API.SQL_TYPE_DATE
bindtypes(x::DateTime) = API.SQL_C_TYPE_TIMESTAMP, API.SQL_TYPE_TIMESTAMP
bindtypes(x::Time) = API.SQL_C_TYPE_TIME, API.SQL_TYPE_TIME
bindtypes(x::DecFP.DecimalFloatingPoint) = API.SQL_C_CHAR, API.SQL_DECIMAL
# bindtypes(x::DecFP.DecimalFloatingPoint) = API.SQL_C_NUMERIC
bindtypes(x::UUID) = API.SQL_C_GUID, API.SQL_GUID

const BINDTYPES = [
    Int8, Int16, Int32, Int64,
    UInt8, UInt16, UInt32, UInt64,
    Float32, Float64, DecFP.Dec64, DecFP.Dec128,
    Bool,
    Vector{UInt8}, String, UUID,
    Date, Time, DateTime
]

bindtypes(::Type{T}) where {T} = bindtypes(zero(T))
bindtypes(::Type{Vector{UInt8}}) = bindtypes(UInt8[])
bindtypes(::Type{String}) = bindtypes("")
bindtypes(::Type{T}) where {T <: Dates.TimeType} = bindtypes(T(0))
bindtypes(::Type{UUID}) = bindtypes(UUID(0))

# used for create table column type definitions
typeprecision(::Type{DecFP.Dec64}) = 16
typeprecision(::Type{DecFP.Dec128}) = 35
typeprecision(::Type{Float64}) = 15
typeprecision(::Type{Float32}) = 7
typeprecision(T) = 0
typescale(T) = 6

mutable struct Binding
    valuetype::API.SQLSMALLINT # C type for storage
    parametertype::API.SQLSMALLINT # SQL type for driver semantics
    value::Buffer
    bufferlength::API.SQLLEN
    strlen_or_indptr::Vector{Int}
    long::Bool
    totallen::Int
    
    # for binding julia values for execution
    function Binding(stmt, x, i)
        v, p = bindtypes(x)
        b = new()
        b.valuetype = v
        b.parametertype = p
        b.value = Buffer(x)
        b.bufferlength = bufferlength(b.value)
        b.strlen_or_indptr = [Int(x === missing ? API.SQL_NULL_DATA : b.bufferlength)]
        bindparam(stmt, i, b)
        return b
    end

    # for creating bindings for fetching data
    function Binding(stmt, columnar, i, ctype, sqltype, columnsize, nullable, long, rows)
        b = new()
        b.valuetype = ctype
        b.parametertype = sqltype
        b.value = Buffer(ctype, columnsize, rows, nullable)
        b.bufferlength = columnsize
        # zeroed: MariaDB Connector/ODBC leaves the indicator of a non-NULL BIT value unwritten in a
        # columnar fetch, and leftover memory equal to SQL_NULL_DATA would read as `missing`
        b.strlen_or_indptr = zeros(Int, rows)
        if columnar
            bindcol(stmt, i, b)
        end
        b.long = long
        b.totallen = 0
        return b
    end
end

function update!(stmt, b::Binding, @nospecialize(x), i)
    update!(b.value, x)
    v, p = bindtypes(x)
    b.valuetype = v
    b.parametertype = p
    b.bufferlength = bufferlength(b.value)
    b.strlen_or_indptr[1] = Int(x === missing ? API.SQL_NULL_DATA : bufferlength(b.value))
    bindparam(stmt, i, b)
    return
end

# SQL Server rejects SQL_VARCHAR/SQL_VARBINARY parameters whose ColumnSize exceeds 8000 with HY104 "Invalid precision value";
# its documented way to bind larger values (varchar(max), nvarchar(max), varbinary(max)) is ColumnSize = 0
# (SQL_SS_LENGTH_UNLIMITED). Other drivers ignore ColumnSize for character/binary input parameters. (#393, #356)
const MAX_BOUND_COLUMN_SIZE = 8000

function paramcolumnsize(b::Binding)
    cs = columnsize(b.value)
    return (b.valuetype == API.SQL_C_CHAR || b.valuetype == API.SQL_C_BINARY) && cs > MAX_BOUND_COLUMN_SIZE ? 0 : cs
end

# unpack Binding/Buffer to call SQLBindParameter
function bindparam(stmt, i, b::Binding)
    # SQL_VARCHAR can lose Unicode through the server code page even when the target is nvarchar.
    unicode = b.parametertype == API.SQL_VARCHAR && b.value.buffer isa String && !isascii(b.value.buffer)
    sqltype = unicode ? API.SQL_WVARCHAR : b.parametertype
    return API.bindparam(stmt, i, API.SQL_PARAM_INPUT,
        b.valuetype, sqltype, unicode ? 0 : paramcolumnsize(b), decimaldigits(b.value), pointer(b.value), b.bufferlength, pointer(b.strlen_or_indptr))
end

# if no bindings have been made yet, allocate them fresh
bindparams(stmt, params, ::Nothing) = [Binding(stmt, x, i) for (i, x) in enumerate(params)]

# Bindings are being re-used, update w/ new values
function bindparams(stmt, params, bindings)
    for (i, x) in enumerate(params)
        update!(stmt, bindings[i], x, i)
    end
    return bindings
end

# using Binding/Buffer for data fetching
getbindings(stmt, columnar, ctypes, sqltypes, columnsizes, nullables, longtexts, rows) =
    [Binding(stmt, columnar, i, ctypes[i], sqltypes[i], columnsizes[i], nullables[i], longtexts[i], rows) for i = 1:length(ctypes)]

@noinline getdataerror(stmt) = error(API.diagnostics(stmt))
# a failed SQLGetData leaves strlen_or_indptr and the buffer unset; reading them turned the garbage into data (#337)
checkgetdata(stmt, status) = (status == API.SQL_ERROR || status == API.SQL_INVALID_HANDLE) && getdataerror(stmt)

function getdata(stmt, i, b::Binding)
    variable = b.valuetype in (API.SQL_C_CHAR, API.SQL_C_WCHAR, API.SQL_C_BINARY)
    terminator = b.valuetype == API.SQL_C_CHAR ? 1 :
        b.valuetype == API.SQL_C_WCHAR ? sizeof(API.sqlwcharsize()) : 0
    b.totallen = 0
    while true
        available = b.bufferlength - b.totallen
        status = GC.@preserve stmt b API.SQLGetData(API.getptr(stmt), i, b.valuetype,
            pointer(b.value, b.totallen + 1), available, b.strlen_or_indptr)
        checkgetdata(stmt, status)
        # SQL_NO_DATA leaves both output arguments undefined. A complete value
        # must have supplied its final length on the preceding successful call.
        status == API.SQL_NO_DATA && error("SQLGetData returned no data before column $i was complete")
        status in (API.SQL_SUCCESS, API.SQL_SUCCESS_WITH_INFO) ||
            error("SQLGetData returned unexpected status $status for column $i")
        ind = b.strlen_or_indptr[1]
        if ind == API.SQL_NULL_DATA || !variable
            b.totallen = ind
            return
        end
        capacity = max(0, available - terminator)
        terminator > 1 && (capacity -= capacity % terminator)
        if 0 <= ind <= capacity
            b.totallen += ind
            return
        end
        (status == API.SQL_SUCCESS_WITH_INFO && (ind == API.SQL_NO_TOTAL || ind > capacity)) ||
            error("SQLGetData returned an invalid length for column $i")
        # The indicator describes the data remaining before this call. Binary
        # chunks use the full buffer; character chunks reserve a terminator.
        b.totallen += capacity
        b.bufferlength = ind == API.SQL_NO_TOTAL ? max(2 * b.bufferlength, 2 * terminator, 1) :
            b.totallen + ind - capacity + terminator
        resize!(b.value.buffer, b.bufferlength)
    end
end

bindcol(stmt, i, b::Binding) = API.SQLBindCol(API.getptr(stmt), i, 
    b.valuetype, pointer(b.value), b.bufferlength, b.strlen_or_indptr)

function jlcast(::Type{T}, bytes) where {T <: DecFP.DecimalFloatingPoint}
    x = rstrip(String(bytes), '\0')
    parse(T, x)
end
jlcast(::Type{Vector{UInt8}}, bytes) = copy(bytes)
jlcast(::Type{String}, bytes) = String(bytes)

# TIME columns are fetched as text, "hh:mm[:ss[.fffffffff]]", because SQL_TIME_STRUCT has no fractional seconds
function jlcast(::Type{Time}, bytes)
    t = parsetime(bytes)
    t === nothing && throw(ArgumentError("TIME value \"$(String(copy(bytes)))\" is not a time of day between 00:00:00 and 23:59:59.999999999"))
    return t
end

isdigitbyte(b) = UInt8('0') <= b <= UInt8('9')

# the Time in `b`, or `nothing` if it is not a time of day; fractional digits past nanoseconds are dropped
function parsetime(b)
    n = length(b)
    i = 1
    h = 0
    while i <= n && isdigitbyte(b[i])
        i > 2 && return nothing
        h = 10h + (b[i] - UInt8('0'))
        i += 1
    end
    (i == 1 || i + 2 > n || b[i] != UInt8(':') || !isdigitbyte(b[i + 1]) || !isdigitbyte(b[i + 2])) && return nothing
    m = 10 * (b[i + 1] - UInt8('0')) + (b[i + 2] - UInt8('0'))
    i += 3
    s = 0
    if i <= n && b[i] == UInt8(':')
        (i + 2 > n || !isdigitbyte(b[i + 1]) || !isdigitbyte(b[i + 2])) && return nothing
        s = 10 * (b[i + 1] - UInt8('0')) + (b[i + 2] - UInt8('0'))
        i += 3
    end
    ns = 0
    if i <= n && b[i] == UInt8('.')
        i += 1
        digits = 0
        while i <= n && isdigitbyte(b[i])
            if digits < 9
                ns = 10ns + (b[i] - UInt8('0'))
                digits += 1
            end
            i += 1
        end
        digits == 0 && return nothing
        ns *= 10^(9 - digits)
    end
    (i <= n || h > 23 || m > 59 || s > 59) && return nothing
    return Time(Nanosecond(ns + 1_000_000_000 * (s + 60 * (m + 60 * h))))
end

# given the SQL type as described by the driver library
# what is the C storage needed for data transfer, and
# final Julia type (that may involve conversions from C layout)
function fetchtypes(x, prec, unsigned::Bool=false)
    if x == API.SQL_DECIMAL
        if prec > 16
            return (API.SQL_C_CHAR, DecFP.Dec128)
        else
            # return (API.SQL_C_NUMERIC, DecFP.Dec64)
            return (API.SQL_C_CHAR, DecFP.Dec64)
        end
    elseif x == API.SQL_NUMERIC
        if prec > 16
            return (API.SQL_C_CHAR, DecFP.Dec128)
        else
            return (API.SQL_C_CHAR, DecFP.Dec64)
        end
    elseif x == API.SQL_SMALLINT
        return unsigned ? (API.SQL_C_USHORT, UInt16) : (API.SQL_C_SSHORT, Int16)
    elseif x == API.SQL_INTEGER
        return unsigned ? (API.SQL_C_ULONG, UInt32) : (API.SQL_C_SLONG, Int32)
    elseif x == API.SQL_REAL
        return (API.SQL_C_FLOAT, Float32)
    elseif x == API.SQL_FLOAT || x == API.SQL_DOUBLE
        return (API.SQL_C_DOUBLE, Float64)
    elseif x == API.SQL_BIT
        return (API.SQL_C_BIT, Bool)
    elseif x == API.SQL_TINYINT
        return unsigned ? (API.SQL_C_UTINYINT, UInt8) : (API.SQL_C_STINYINT, Int8)
    elseif x == API.SQL_BIGINT
        return unsigned ? (API.SQL_C_UBIGINT, UInt64) : (API.SQL_C_SBIGINT, Int64)
    elseif x == API.SQL_BINARY || x == API.SQL_VARBINARY || x == API.SQL_LONGVARBINARY
        return (API.SQL_C_BINARY, Vector{UInt8})
    elseif x == API.SQL_TYPE_DATE
        return (API.SQL_C_TYPE_DATE, Date)
    elseif x == API.SQL_TYPE_TIMESTAMP
        return (API.SQL_C_TYPE_TIMESTAMP, DateTime)
    elseif x == API.SQL_TYPE_TIME
        return (API.SQL_C_CHAR, Time)
    elseif x == API.SQL_GUID
        return (API.SQL_C_GUID, UUID)
    else
        return (API.SQL_C_CHAR, String)
    end
end

const RESERVED = Set(["local", "global", "export", "let",
    "for", "struct", "while", "const", "continue", "import",
    "function", "if", "else", "try", "begin", "break", "catch",
    "return", "using", "baremodule", "macro", "finally",
    "module", "elseif", "end", "quote", "do"])

normalizename(name::Symbol) = name
function normalizename(name::String)::Symbol
    uname = strip(Unicode.normalize(name))
    id = Base.isidentifier(uname) ? uname : map(c->Base.is_id_char(c) ? c : '_', uname)
    cleansed = string((isempty(id) || !Base.is_id_start_char(id[1]) || id in RESERVED) ? "_" : "", id)
    return Symbol(replace(cleansed, r"(_)\1+"=>"_"))
end
