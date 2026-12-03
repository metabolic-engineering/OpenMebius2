classdef ExperimentInputUpdateService
    % EXPERIMENTINPUTUPDATESERVICE Validate all inputs before calculating them.
    methods
        function outcome = apply(obj, model, experiments, tables, calculate)
            obj.validate(model, experiments, tables);
            collection = experiments.getCollection();
            oldData = collection.Data;
            oldInfo = collection.InfoTable;
            oldUptake = collection.UptakeTable;
            oldUptakeFull = collection.UptakeTableFull;
            oldTracer = collection.TracerTable;
            oldTracerFull = collection.TracerTableFull;
            try
                outcome = calculate();
                if ~outcome.isSuccess()
                    restore();
                end
            catch exception
                restore();
                rethrow(exception);
            end
            function restore()
                collection.replaceData(oldData);
                collection.replaceInfoTable(oldInfo);
                collection.replaceUptakeTables(oldUptake, oldUptakeFull);
                collection.replaceTracerTables(oldTracer, oldTracerFull);
            end
        end

        function validate(~, model, experiments, tables)
            validator = openmebius.domain.experiment.ExperimentEditValidator();
            names = experiments.getExpList();
            report = validator.validateShape(tables.Information, ["mu", "ODi", "ODf"], names);
            assertReport(report);
            info = tables.Information{:,:};
            if ~isnumeric(info) || ~isreal(info) || any(~isfinite(info), 'all') || ...
                    any(info(:,1) <= 0 | info(:,2) < 0 | info(:,3) <= info(:,2))
                error("OpenMebius2:ExperimentInput:InvalidInformation", ...
                    "Each experiment requires finite mu > 0 and ODf > ODi >= 0.");
            end
            reference = experiments.getUptakeTable();
            report = validator.validateUptake(tables.Uptake, ...
                reference.Properties.VariableNames, names);
            assertReport(report);
            reference = experiments.getTracerTable();
            definitions = model.getTableLabelView();
            report = validator.validateTracer(tables.Tracer, ...
                reference.Properties.VariableNames, names, definitions.Name);
            assertReport(report);
            substrates = model.getSubstrateTable();
            for column = 1:width(tables.Tracer)
                substrate = string(tables.Tracer.Properties.VariableNames{column});
                match = substrates(string(substrates.Metabolite) == substrate, :);
                count = double(match.Carbon{1});
                available = string(definitions.Name(cell2mat(definitions.Num) == count));
                for row = 1:height(tables.Tracer)
                    text = string(tables.Tracer{row,column});
                    if ismissing(text) || strlength(strtrim(text)) == 0
                        continue
                    end
                    parts = strip(split(split(text, ';'), '~', 2));
                    if size(parts,2) ~= 2
                        error("OpenMebius2:ExperimentInput:InvalidTable", ...
                            "Each tracer must use the label~ratio format.");
                    end
                    openmebius.domain.experiment.TracerInputValidator.validateMixture( ...
                        parts(:,1), str2double(parts(:,2)), available);
                end
            end
        end
    end
end

function assertReport(report)
if ~report.IsValid
    error("OpenMebius2:ExperimentInput:InvalidTable", "%s", report.ErrorMessage);
end
end
