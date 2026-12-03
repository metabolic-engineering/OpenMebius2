classdef MatlabLiteral
    % MATLABLITERAL Serialize data as MATLAB expressions, never executable input.
    methods (Static)
        function code = encode(value)
            encode = @openmebius.infrastructure.project.MatlabLiteral.encode;
            if ischar(value)
                if isrow(value) && all(double(value) >= 32)
                    code = "'" + replace(string(value), "'", "''") + "'";
                else
                    code = "char(" + string(mat2str(double(value))) + ")";
                end
            elseif isstring(value)
                parts = strings(numel(value),1);
                for i = 1:numel(value)
                    if ismissing(value(i))
                        parts(i) = "string(missing)";
                    else
                        parts(i) = "string(" + encode(char(value(i))) + ")";
                    end
                end
                if isempty(parts)
                    code = "strings(" + join(string(size(value)), ',') + ")";
                else
                    code = "reshape([" + join(parts, ',') + "]," + string(mat2str(size(value))) + ")";
                end
            elseif isnumeric(value) || islogical(value)
                code = string(mat2str(value,17));
                if ~isa(value,'double')
                    code = string(class(value)) + "(" + code + ")";
                end
                code = "reshape(" + code + "," + string(mat2str(size(value))) + ")";
            elseif iscell(value)
                parts = strings(numel(value),1);
                for i = 1:numel(value)
                    parts(i) = encode(value{i});
                end
                code = "reshape({" + join(parts, ',') + "}," + string(mat2str(size(value))) + ")";
            elseif istable(value)
                parts = strings(0,1);
                for name = string(value.Properties.VariableNames)
                    parts(end+1,1) = encode(value.(name)); %#ok<AGROW>
                end
                parts(end+1,1) = "'VariableNames'," + encode(value.Properties.VariableNames);
                if ~isempty(value.Properties.RowNames)
                    parts(end+1,1) = "'RowNames'," + encode(value.Properties.RowNames);
                end
                code = "table(" + join(parts, ',') + ")";
            elseif isstruct(value) && isscalar(value)
                fields = fieldnames(value);
                parts = strings(numel(fields),1);
                for i = 1:numel(fields)
                    parts(i) = encode(fields{i}) + ",{" + encode(value.(fields{i})) + "}";
                end
                code = "struct(" + join(parts, ',') + ")";
            else
                error("OpenMebius2:Replay:UnsupportedValue", ...
                    "Cannot serialize a value of class %s and size %s.", class(value), mat2str(size(value)));
            end
        end

        function lines = assignments(prefix, value)
            lines = strings(0,1);
            if isstruct(value) && isscalar(value) && ~isempty(fieldnames(value))
                for field = string(fieldnames(value)).'
                    child = prefix + ".(" + ...
                        openmebius.infrastructure.project.MatlabLiteral.encode(char(field)) + ")";
                    if isvarname(field)
                        child = prefix + "." + field;
                    end
                    lines = [lines; openmebius.infrastructure.project ...
                        .MatlabLiteral.assignments(child, value.(field))]; %#ok<AGROW>
                end
            else
                lines = prefix + " = " + ...
                    openmebius.infrastructure.project.MatlabLiteral.encode(value) + ";";
            end
        end
    end
end
