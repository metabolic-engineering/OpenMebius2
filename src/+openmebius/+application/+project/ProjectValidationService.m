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
                    selected = string(batches.exp{i});
                    openmebius.application.project.ProjectValidationService.checkTimeCourse(config,selected);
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

    methods (Static)
        function config = checkTimeCourse(config,names)
            if ~config.isINSTMFA
                return
            end
            if ~startsWith(lower(string(config.algorithm)),"inst-")
                error("OpenMebius2:API:UnsupportedAnalysis", ...
                    "Select inst-fisher, inst-adjoint or inst-collocation for an INST-MFA batch.");
            end
            inst = config.INSTMFA;
            names = string(names(:));
            if isempty(inst.timePointsExpName)
                inst.timePointsExpName = names;
            end
            if numel(inst.timePoints)~=numel(names) || numel(names)<2 || ...
                    any(diff(inst.timePoints(:))<=0) || ~isequal(string(inst.timePointsExpName(:)),names)
                error("OpenMebius2:API:TimeOrder", ...
                    "Specify a strictly increasing time for each experiment in selection order.");
            end
            if isempty(inst.poolSize) || any(inst.poolSize(:)<=0)
                error("OpenMebius2:API:PoolSizes","Supply positive pool sizes for INST-MFA.");
            end
            config.INSTMFA = inst;
        end
    end
end
