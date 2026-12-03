function quoteid(conn, str)
    if conn.quoteidentifierchar == '\0'
        conn.quoteidentifierchar = API.getinfostring(conn.dbc, API.SQL_IDENTIFIER_QUOTE_CHAR)[1]
    end
    # avoid double quoting
    if str[1] == conn.quoteidentifierchar && str[end] == conn.quoteidentifierchar
        return str
    else
        return string(conn.quoteidentifierchar, str, conn.quoteidentifierchar)
    end
end

sqltype(conn, ::Type{Union{T, Missing}}) where {T} = sqltype(conn, T)
# an all-missing column has no values, so it gets the type `missing` binds as, i.e. the string type (#342)
sqltype(conn, ::Type{Missing}) = sqltype(conn, String)

# the BINDTYPES key a column of type T is created with: any AbstractString binds as a String (#330)
loadtype(::Type{T}) where {T} = T <: AbstractString ? String : T

# drivers may report only one of the ODBC floating point types (SQL Server has no SQL_DOUBLE row, MariaDB no SQL_REAL
# row); without a fallback the column silently became the default VARCHAR type (#333)
const SQLTYPE_FALLBACKS = Dict(API.SQL_DOUBLE => (API.SQL_FLOAT,), API.SQL_REAL => (API.SQL_FLOAT, API.SQL_DOUBLE))

# SQLGetTypeInfo reports the maximum size the server supports for a type, which is not always a size a column can be
# declared with: MariaDB Connector/ODBC >= 3.1.21 reports 65535 (the row-size limit in bytes) for VARCHAR/VARBINARY
# where older versions reported 255, and VARCHAR(65535) fails with "Column length too big" on utf8mb4 tables (#392).
# Above SQL Server's 8000 (the largest known-good value) fall back to the classic 255.
columnsizeparam(columnsize) = columnsize > 8000 ? 255 : columnsize

function sqltype(conn, T)
    if isempty(conn.types)
        types = Tables.columntable(Cursor(API.gettypes(conn.dbc)))
        conn.alltypes = types
        i = findfirst(==(API.SQL_VARCHAR), types.DATA_TYPE)
        if i === nothing
            defaultT = "VARCHAR(255)"
        else
            defaultT = types.TYPE_NAME[i] * "($(columnsizeparam(types.COLUMN_SIZE[i])))"
        end
        for jlT in BINDTYPES
            _, sqlT = bindtypes(jlT)
            # an unsigned integer gets the driver's unsigned type of its width when there is one (MariaDB TINYINT
            # UNSIGNED, SQL Server tinyint), else the wider SQL type it binds as
            i = jlT <: Unsigned ? findfirst(j -> isequal(types.DATA_TYPE[j], unsignedsqltype(jlT)) && isequal(types.UNSIGNED_ATTRIBUTE[j], 1), eachindex(types.DATA_TYPE)) : nothing
            i === nothing && (i = findfirst(==(sqlT), types.DATA_TYPE))
            for t in get(SQLTYPE_FALLBACKS, sqlT, ())
                i === nothing || break
                i = findfirst(==(t), types.DATA_TYPE)
            end
            nm = i !== nothing ? types.TYPE_NAME[i] : defaultT
            # for a type whose only parameter is "scale" (SQL Server datetime2), COLUMN_SIZE is its display size,
            # not a scale, so the type keeps its default scale
            if i !== nothing && types.CREATE_PARAMS[i] !== missing && types.CREATE_PARAMS[i] != "scale" && nm != "DOUBLE" && nm != "FLOAT"
                nm *= occursin(',', types.CREATE_PARAMS[i]) ? "($(typeprecision(jlT)),$(typescale(jlT)))" : "($(columnsizeparam(types.COLUMN_SIZE[i])))"
            end
            conn.types[jlT] = nm
        end
    end
    return conn.types[loadtype(T)]
end

unsignedsqltype(::Type{UInt8}) = API.SQL_TINYINT
unsignedsqltype(::Type{UInt16}) = API.SQL_SMALLINT
unsignedsqltype(::Type{UInt32}) = API.SQL_INTEGER
unsignedsqltype(::Type{UInt64}) = API.SQL_BIGINT

checkdupnames(names) = length(unique(map(x->lowercase(String(x)), names))) == length(names) || error("duplicate case-insensitive column names detected; sqlite doesn't allow duplicate column names and treats them case insensitive")

function createtable(conn::Connection, nm::AbstractString, sch::Tables.Schema; debug::Bool=false, quoteidentifiers::Bool=true, createtableclause::AbstractString="CREATE TABLE", columnsuffix=Dict())
    names = sch.names
    checkdupnames(names)
    types = [sqltype(conn, T) for T in sch.types]
    columns = (string(quoteidentifiers ? quoteid(conn, String(names[i])) : names[i], ' ', types[i], ' ', get(columnsuffix, names[i], "")) for i = 1:length(names))
    debug && @info "executing create table statement: `$createtableclause $nm ($(join(columns, ", ")))`"
    return DBInterface.execute(conn, "$createtableclause $nm ($(join(columns, ", ")))")
end

"""
    ODBC.load(table, conn, name; append=true, quoteidentifiers=true, limit=typemax(Int64), createtableclause=nothing, columnsuffix=Dict(), debug=false)
    table |> ODBC.load(conn, name; append=true, quoteidentifiers=true, limit=typemax(Int64), createtableclause=nothing, columnsuffix=Dict(), debug=false)

Attempts to take a Tables.jl source `table` and load into the database represented by `conn` with table name `name`.

It first detects the `Tables.Schema` of the table source and generates a `CREATE TABLE` statement
with the appropriate column names and types. If no table name is provided, one will be autogenerated, like `odbcjl_xxxxx`.
The `CREATE TABLE` clause can be provided manually by passing the `createtableclause` keyword argument, which
would allow specifying a temporary table or `if not exists`.
Column definitions can also be enhanced by providing arguments to `columnsuffix` as a `Dict` of 
column name (given as a `Symbol`) to a string of the enhancement that will come after name and type like
`[column name] [column type] enhancements`. This allows, for example, specifying the charset of a string column
by doing something like `columnsuffix=Dict(:Name => "CHARACTER SET utf8mb4")`.

Do note that databases vary wildly in requirements for `CREATE TABLE` and column definitions
so it can be extremely difficult to load data generically. You may just need to tweak some of the provided
keyword arguments, but you may also need to execute the `CREATE TABLE` and `INSERT` statements
yourself. If you run into issues, you can [open an issue](https://github.com/JuliaDatabases/ODBC.jl/issues) and
we can see if there's something we can do to make it easier to use this function.
"""
function load end

load(conn::Connection, table::AbstractString="odbcjl_"*Random.randstring(5); kw...) = x->load(x, conn, table; kw...)

function load(itr, conn::Connection, name::AbstractString="odbcjl_"*Random.randstring(5); append::Bool=true, quoteidentifiers::Bool=true, debug::Bool=false, limit::Integer=typemax(Int64), kw...)
    # get data
    rows = Tables.rows(itr)
    sch = Tables.schema(rows)
    if sch === nothing
        # we want to ensure we always have a schema, so materialize if needed
        rows = Tables.rows(columntable(rows))
        sch = Tables.schema(rows)
    end
    # ensure table exists
    if quoteidentifiers
        name = quoteid(conn, name)
    end
    try
        createtable(conn, name, sch; quoteidentifiers=quoteidentifiers, debug=debug, kw...)
    catch e
        @warn "error creating table" (e, catch_backtrace())
    end
    if !append
        DBInterface.execute(conn, "DELETE FROM $name")
    end
    # start a transaction for inserting rows
    transaction(conn) do
        params = chop(repeat("?,", length(sch.names)))
        stmt = DBInterface.prepare(conn, "INSERT INTO $name VALUES ($params)")
        for (i, row) in enumerate(rows)
            i > limit && break
            debug && @info "inserting row $i; $(Tables.Row(row))"
            DBInterface.execute(stmt, Tables.Row(row); debug=debug)
        end
    end

    return name
end

function transaction(f::Function, conn)
    API.setcommitmode(conn.dbc, false)
    try
        f()
        API.endtran(conn.dbc, true)
    catch
        API.endtran(conn.dbc, false)
        rethrow()
    finally
        API.setcommitmode(conn.dbc, true)
    end
end
