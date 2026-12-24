classdef BatchExecutionCoordinator
    % BATCHEXECUTIONCOORDINATOR Coordinates all runnable batch entries.

    properties (SetAccess = private)
        RunService
        ArtifactRepository
    end

    methods

        function obj = BatchExecutionCoordinator(options)

            arguments
                options.RunService = ...
                    openmebius.application.batch.BatchRunService()
                options.ArtifactRepository = ...
                    openmebius.infrastructure.result ...
                    .ResultArtifactRepository()
            end

            obj.RunService = options.RunService;
            obj.ArtifactRepository = options.ArtifactRepository;

        end % constructor

        function [batchTable, result] = run( ...
                obj, batchTable, model, experiments, resultLocation, ...
                provenances, options)

            arguments
                obj (1, 1) openmebius.application.batch ...
                    .BatchExecutionCoordinator
                batchTable table
                model
                experiments
                resultLocation (1, 1) ...
                    openmebius.domain.result.ResultLocation
                provenances cell
                options.Controller = []
                options.ProgressReporter (1, 1) function_handle = @(~) []
                options.CheckpointWriter (1, 1) function_handle = @(~) []
                options.MessageReporter (1, 1) function_handle = @(~) []
                options.ResultReporter (1, 1) function_handle = @(~) []
            end

            result = openmebius.application.batch.BatchExecutionResult(true);
            numberOfBatches = height(batchTable);
            progressTracker = openmebius.application.batch ...
                .BatchProgressTracker( ...
                batchTable, model, options.ProgressReporter);

            if numel(provenances) ~= numberOfBatches
                error( ...
                    "OpenMebius2:BatchExecutionCoordinator:" + ...
                    "ProvenanceCountMismatch", ...
                    "Each batch entry must have one prepared provenance value.");
            end

            for i = 1:numberOfBatches
                entryStatus = string(batchTable.config(i).status);

                if openmebius.domain.batch.BatchConfig ...
                        .isTerminalStatus(entryStatus)
                    continue
                end

                if entryStatus ~= "ready"
                    progressTracker.reportStatus(i, "question");
                    continue
                end

                if batchTable.config(i).deleteResultFile
                    if openmebius.domain.batch.InheritedBatchConfig ...
                            .isInherited(batchTable.config(i))
                        obj.ArtifactRepository.deleteBatchArtifacts( ...
                            resultLocation, batchTable.id(i), PreserveInheritance = true);
                    else
                        obj.ArtifactRepository.deleteBatchArtifacts( ...
                            resultLocation, batchTable.id(i));
                    end
                end

                provenance = provenances{i};

                if ~isstruct(provenance) || ~isscalar(provenance)
                    error( ...
                        "OpenMebius2:BatchExecutionCoordinator:" + ...
                        "MissingProvenance", ...
                        "Runnable batch %s has no prepared provenance.", ...
                        batchTable.id(i));
                end

                progressTracker.reportStatus(i, "running");
                try
                    analysisResult = obj.RunService.run( ...
                        model, ...
                        experiments, ...
                        batchTable.exp(i), ...
                        batchTable.config(i), ...
                        resultLocation, ...
                        batchTable.id(i), ...
                        Controller = options.Controller, ...
                        Provenance = provenance, ...
                        MessageReporter = options.MessageReporter, ...
                        ResultReporter = options.ResultReporter, ...
                        ProgressReporter = @(phase, completed, total) ...
                        progressTracker.reportAnalysisProgress( ...
                        i, phase, completed, total));
                catch exception
                    progressTracker.reportStatus(i, "error");
                    rethrow(exception);
                end

                if analysisResult.isCanceled()
                    progressTracker.reportStatus(i, "canceled");
                    result = analysisResult;
                    break
                end

                if analysisResult.isFailure()
                    result = analysisResult;
                    batchTable.config(i).status = "error";
                    progressTracker.reportStatus(i, "error");
                    options.CheckpointWriter(batchTable);
                    continue
                end

                batchTable.config(i).status = "finished";
                progressTracker.reportStatus(i, "finished");
                options.CheckpointWriter(batchTable);
                % Publish after persisting status and all CI/suggestion phases.
                options.ResultReporter(struct('ID', batchTable.id(i)));
            end

        end % run

    end % methods

end % classdef
