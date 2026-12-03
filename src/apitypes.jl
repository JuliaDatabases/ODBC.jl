using Dates, UUIDs

# Julia mapping C structs
struct SQLDate <: Dates.AbstractTime
    year::Int16
    month::Int16
    day::Int16
end

Base.show(io::IO,x::SQLDate) = show(io, Date(x))
SQLDate(x::Dates.Date) = SQLDate(Dates.yearmonthday(x)...)
SQLDate() = SQLDate(0,0,0)
Base.zero(::Type{SQLDate}) = SQLDate()
import Base: ==
==(x::SQLDate, y::Dates.Date) = x.year == Dates.year(y) && x.month == Dates.month(y) && x.day == Dates.day(y)
==(y::Dates.Date, x::SQLDate) = x.year == Dates.year(y) && x.month == Dates.month(y) && x.day == Dates.day(y)
# An all-zero struct is what a columnar buffer holds for a NULL value, which is never read; any other struct must be
# a valid date: MariaDB returns invalid dates such as 2020-00-00 or 2020-02-31 as they are stored, and the
# arithmetic below would otherwise roll them over to 2019-12-31 or 2020-03-02.
isnullplaceholder(x) = x == typeof(x)()
@noinline invalidvalue(kind, x) = throw(ArgumentError("the driver returned $kind $(x.year)-$(x.month)-$(x.day)" *
    (x isa SQLTimestamp ? " $(x.hour):$(x.minute):$(x.second).$(x.fraction)" : "") * ", which is not a valid $kind"))
validdate(y, m, d) = 1 <= m <= 12 && 1 <= d <= Dates.daysinmonth(y, m)
function Dates.Date(x::SQLDate)
    isnullplaceholder(x) || validdate(x.year, x.month, x.day) || invalidvalue("date", x)
    return Date(Dates.UTD(Dates.totaldays(x.year, max(x.month, 1), x.day)))
end

struct SQLTime <: Dates.AbstractTime
    hour::Int16
    minute::Int16
    second::Int16
end

Base.show(io::IO,x::SQLTime) = show(io, Time(x))
SQLTime(x::Dates.Time) = SQLTime(Dates.hour(x), Dates.minute(x), Dates.second(x))
Dates.Time(x::SQLTime) = Time(Dates.Nanosecond(1000000000 * x.second + 60000000000 * x.minute + 3600000000000 * x.hour))
SQLTime() = SQLTime(0,0,0)
Base.zero(::Type{SQLTime}) = SQLTime()

struct SQLTimestamp <: Dates.AbstractTime
    year::Int16
    month::Int16
    day::Int16
    hour::Int16
    minute::Int16
    second::Int16
    fraction::Int32 #nanoseconds
end

Base.show(io::IO,x::SQLTimestamp) = show(io, DateTime(x))
function SQLTimestamp(x::Dates.DateTime)
    y, m, d = Dates.yearmonthday(x)
    h, mm, s = Dates.hour(x), Dates.minute(x), Dates.second(x)
    frac = Dates.millisecond(x) * 1_000_000
    return SQLTimestamp(y, m, d, h, mm, s, frac)
end
SQLTimestamp() = SQLTimestamp(0,0,0,0,0,0,0)
Base.zero(::Type{SQLTimestamp}) = SQLTimestamp()
==(x::SQLTimestamp, y::Dates.DateTime) = x.year == Dates.year(y) && x.month == Dates.month(y) && x.day == Dates.day(y) &&
                                   x.hour == Dates.hour(y) && x.minute == Dates.minute(y) && x.second == Dates.second(y)
==(y::Dates.DateTime, x::SQLTimestamp) = x.year == Dates.year(y) && x.month == Dates.month(y) && x.day == Dates.day(y) &&
                               x.hour == Dates.hour(y) && x.minute == Dates.minute(y) && x.second == Dates.second(y)
function Dates.DateTime(x::SQLTimestamp)
    isnullplaceholder(x) || (validdate(x.year, x.month, x.day) && 0 <= x.hour <= 23 && 0 <= x.minute <= 59 &&
        0 <= x.second <= 59 && 0 <= x.fraction <= 999_999_999) || invalidvalue("timestamp", x)
    return DateTime(Dates.UTM((x.fraction ÷ 1_000_000) + 1000 * (x.second + 60 * x.minute + 3600 * x.hour + 86400 * Dates.totaldays(x.year, max(x.month, 1), x.day))))
end

# SQLGUID is the SQL_C_GUID transfer struct: Data1/Data2/Data3 are native-endian integers and Data4 is 8 raw bytes,
# so on little-endian machines its 16 bytes are not the big-endian byte order of a `UUID` (#366)
struct SQLGUID
    Data1::UInt32
    Data2::UInt16
    Data3::UInt16
    Data4::NTuple{8, UInt8}
end

SQLGUID() = SQLGUID(0, 0, 0, ntuple(_ -> 0x00, 8))
Base.zero(::Type{SQLGUID}) = SQLGUID()
Base.show(io::IO, x::SQLGUID) = show(io, UUID(x))

function SQLGUID(u::UUID)
    v = u.value
    return SQLGUID(UInt32(v >> 96), UInt16((v >> 80) & 0xffff), UInt16((v >> 64) & 0xffff), ntuple(i -> UInt8((v >> (8 * (8 - i))) & 0xff), 8))
end

function UUIDs.UUID(g::SQLGUID)
    lo = UInt64(0)
    for b in g.Data4
        lo = (lo << 8) | b
    end
    return UUID((UInt128(g.Data1) << 96) | (UInt128(g.Data2) << 80) | (UInt128(g.Data3) << 64) | lo)
end

const SQL_MAX_NUMERIC_LEN = 16
struct SQLNumeric
    precision::SQLCHAR
    scale::SQLSCHAR
    sign::SQLCHAR
    val::NTuple{SQL_MAX_NUMERIC_LEN,SQLCHAR}
end

Base.show(io::IO,x::SQLNumeric) = print(io,"SQLNumeric($(x.sign == 1 ? '+' : '-') precision: $(x.precision) scale: $(x.scale) val: $(x.val))")
SQLNumeric() = SQLNumeric(0,0,0,(0,))
