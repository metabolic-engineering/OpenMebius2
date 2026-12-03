classdef ProjectValidationService
    % PROJECTVALIDATIONSERVICE Read-only readiness checks shared by clients.

    methods
        function report = validate(~, model, experiments, batch)
            errors = strings(0, 1);
            warnings = strings(0, 1);
            if ~isempty(model.getInvalidModelRowIdx()) || ...
                    ~isempty(model.getInvalidMSRowIdx()) || ...
                    ~isempty(model.getInvalidAtomRowIdx())
                errors(end + 1, 1) = "The model contains invalid rows.";
            end
            names = string(experiments.getExpList());
            if isempty(names)
                errors(end + 1, 1) = "No experiment workbooks have been imported.";
            elseif ~experiments.hasCalculatedMDV()
                errors(end + 1, 1) = "MDV data is missing. Call calculateMDV before run.";
            end
            batches = batch.getBatch();
            if isempty(batches)
                errors(end + 1, 1) = "No batches are configured. Call addBatch before run.";
            end
            readyIDs = strings(0, 1);
            for i = 1:height(batches)
                config = batches.config(i);
                if string(config.status) ~= "ready"
                    continue
                end
                readyIDs(end + 1, 1) = batches.id(i); %#ok<AGROW>
                try
                    openmebius.domain.batch.BatchConfig.validate(config);
                    if config.isINSTMFA
                        error("OpenMebius2:API:UnsupportedAnalysis", ...
                            "This API currently supports steady-state MFA only.");
                    end
                    selected = string(batches.exp{i});
                    if isempty(selected) || any(~ismember(selected, names))
                        error("OpenMebius2:API:UnknownExperiment", ...
                            "Batch references missing experiment workbooks.");
                    end
                catch exception
                    errors(end + 1, 1) = batches.name(i) + ": " + ...
                        string(exception.message); %#ok<AGROW>
                end
            end
            if ~isempty(batches) && isempty(readyIDs)
                warnings(end + 1, 1) = "No ready batches; run will not repeat completed analyses.";
            end
            report = struct('IsValid', isempty(errors), 'Errors', errors, ...
                'Warnings', warnings, 'ReadyBatchIDs', readyIDs);
        end
    end
end
